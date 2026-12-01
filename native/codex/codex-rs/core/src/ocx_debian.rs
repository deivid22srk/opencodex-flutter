//! OPENCODEX: ExecBackend — execução de comandos do agente dentro do Debian
//! (proot) no Android (ADR-006).
//!
//! O Codex nativo roda no processo do app (fora do rootfs), mas as ferramentas
//! dele (shell, e qualquer subcomando) precisam enxergar o MESMO sistema de
//! arquivos que o Debian — é o que permite `apt`, `git`, `python`, etc.
//!
//! Camada única de tradução de paths: o workspace do agente é
//! `<rootfs-host>/root/workspace` visto do host e `/root/workspace` visto do
//! convidado (`OCX_WORKSPACE_GUEST`). `cwd` e argumentos com prefixo do
//! workspace são traduzidos; `apply_patch` roda in-process no host e escreve
//! nos MESMOS arquivos (o rootfs é um diretório comum do app), então caminhos
//! do host e relativos funcionam naturalmente.
//!
//! Env vars de controle (definidas pelo Dart em `ocx_init`, whitelist em
//! `codex_mobile::config`):
//! - `OCX_DEBIAN_ROOTFS`   — caminho HOST do rootfs (ex.: `<base>/runtime/rootfs`)
//! - `OCX_PROOT`           — caminho HOST do binário proot (`libproot.so`)
//! - `OCX_PROOT_LOADER`    — caminho HOST do loader (`libproot-loader.so`)
//! - `OCX_PROOT_TMP_DIR`   — PROOT_TMP_DIR (criado pelo Dart antes do start)
//! - `OCX_WORKSPACE_GUEST` — workspace dentro do Debian (padrão `/root/workspace`)
//!
//! Sandbox: o sandbox Linux do Codex (Landlock/seccomp/bwrap) não existe no
//! Android e é desativado pela ausência de código cfg(target_os="android")
//! para ele; a fronteira de isolamento é o sandbox do app + rootfs sob proot
//! (decisão D5 herdada, com aviso honesto na UI de aprovações).

// No host (testes/CI) as funções só são chamadas por testes — o uso em
// produção é cfg(target_os="android") em spawn.rs.
#![allow(dead_code)]

use std::collections::HashMap;
use std::path::Path;
use std::path::PathBuf;

/// Variáveis de ambiente que não devem atravessar para o Debian.
const HOST_ONLY_ENV_KEYS: &[&str] = &[
    "CODEX_HOME", // aponta para path HOST — dentro do Debian é /root/.codex
    "TMPDIR",     // path HOST
    "RUST_LOG",
    "PROOT_LOADER",
    "PROOT_TMP_DIR",
    "PROOT_NO_SECCOMP",
    "OCX_DEBIAN_ROOTFS",
    "OCX_PROOT",
    "OCX_PROOT_LOADER",
    "OCX_PROOT_TMP_DIR",
    "OCX_WORKSPACE_GUEST",
];

/// Ambiente convidado padrão — espelha `defaultChildEnvironment` do app
/// (runtime_manager.dart), que já é validado em produção.
fn guest_default_env() -> Vec<(String, String)> {
    vec![
        ("HOME".to_string(), "/root".to_string()),
        ("LANG".to_string(), "C.UTF-8".to_string()),
        ("LC_ALL".to_string(), "C.UTF-8".to_string()),
        ("TERM".to_string(), "dumb".to_string()),
        (
            "PATH".to_string(),
            "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin".to_string(),
        ),
        ("CODEX_HOME".to_string(), "/root/.codex".to_string()),
        ("USER".to_string(), "root".to_string()),
        ("LOGNAME".to_string(), "root".to_string()),
        ("SHELL".to_string(), "/bin/bash".to_string()),
        ("TMPDIR".to_string(), "/tmp".to_string()),
        ("DEBIAN_FRONTEND".to_string(), "noninteractive".to_string()),
    ]
}

pub(crate) struct DebianRuntime {
    pub rootfs: PathBuf,
    pub proot: PathBuf,
    pub workspace_guest: String,
}

/// Lê a configuração do Debian a partir do ambiente. Retorna `None` quando o
/// app não configurou o ambiente (o chamador então spawna direto — falha
/// honesta se não houver Debian, como no desenho anterior).
pub(crate) fn debian_runtime_from_env() -> Option<DebianRuntime> {
    let rootfs = std::env::var_os("OCX_DEBIAN_ROOTFS")
        .map(PathBuf::from)
        .filter(|p| p.exists())?;
    let proot = std::env::var_os("OCX_PROOT")
        .map(PathBuf::from)
        .filter(|p| p.exists())?;
    let workspace_guest =
        std::env::var("OCX_WORKSPACE_GUEST").unwrap_or_else(|_| "/root/workspace".to_string());
    Some(DebianRuntime {
        rootfs,
        proot,
        workspace_guest,
    })
}

/// Traduz um path HOST do workspace para o equivalente dentro do Debian.
/// Ex.: `<rootfs>/root/workspace/foo` → `/root/workspace/foo`.
pub(crate) fn host_to_guest(path: &Path, rootfs: &Path, workspace_guest: &str) -> Option<String> {
    let host_workspace = rootfs.join(workspace_guest.trim_start_matches('/'));
    let stripped = path.strip_prefix(&host_workspace).ok()?;
    let guest = format!(
        "{}/{}",
        workspace_guest.trim_end_matches('/'),
        stripped.to_string_lossy().replace('\\', "/")
    );
    Some(guest.trim_end_matches('/').to_string())
}

/// Constrói o argv do proot que executa `program args…` dentro do Debian,
/// com cwd traduzido e ambiente convidado (mesma forma validada pelo app:
/// `proot --kill-on-exit --link2symlink -0 -r <rootfs> -b /dev -b /proc
/// -b /sys -w <cwd> /usr/bin/env -i K=V… <program> <args…>`).
pub(crate) fn wrap_command_for_debian(
    runtime: &DebianRuntime,
    program: PathBuf,
    args: Vec<String>,
    cwd_host: &Path,
    env: HashMap<String, String>,
) -> (PathBuf, Vec<String>, PathBuf, HashMap<String, String>) {
    let guest_cwd = host_to_guest(cwd_host, &runtime.rootfs, &runtime.workspace_guest)
        .unwrap_or_else(|| runtime.workspace_guest.clone());

    // Traduz argumentos que carregam paths do workspace host → convidado.
    let translated_args: Vec<String> = args
        .iter()
        .map(|arg| {
            let candidate = Path::new(arg);
            if candidate.is_absolute() {
                host_to_guest(candidate, &runtime.rootfs, &runtime.workspace_guest)
                    .unwrap_or_else(|| arg.clone())
            } else {
                arg.clone()
            }
        })
        .collect();

    // Ambiente convidado: padrões + entradas herdadas do Codex (menos as que
    // carregam paths do host). Config do proot vem como env do PROCESSO proot.
    let mut guest_env: Vec<(String, String)> = guest_default_env();
    for (key, value) in env.iter() {
        if HOST_ONLY_ENV_KEYS.contains(&key.as_str()) {
            continue;
        }
        let value = if value.contains(&runtime.rootfs.to_string_lossy().to_string()) {
            host_to_guest(Path::new(value), &runtime.rootfs, &runtime.workspace_guest)
                .unwrap_or_else(|| value.clone())
        } else {
            value.clone()
        };
        guest_env.push((key.clone(), value));
    }

    let mut argv: Vec<String> = Vec::with_capacity(guest_env.len() + translated_args.len() + 20);
    argv.push("--kill-on-exit".to_string());
    argv.push("--link2symlink".to_string());
    argv.push("-0".to_string());
    argv.push("-r".to_string());
    argv.push(runtime.rootfs.to_string_lossy().to_string());
    for bind in ["/dev", "/proc", "/sys"] {
        argv.push("-b".to_string());
        argv.push(bind.to_string());
    }
    argv.push("-w".to_string());
    argv.push(guest_cwd);
    argv.push("/usr/bin/env".to_string());
    argv.push("-i".to_string());
    for (key, value) in guest_env {
        argv.push(format!("{key}={value}"));
    }
    argv.push(program.to_string_lossy().to_string());
    argv.extend(translated_args);

    (
        runtime.proot.clone(),
        argv,
        runtime.rootfs.clone(), // cwd do PROCESSO proot: raiz rootfs (paths -r são absolutos)
        proot_process_env(),
    )
}

/// Env do processo proot (host): loader + tmp dir + sem seccomp — igual ao
/// `ProotTransport.prootEnv` do app.
fn proot_process_env() -> HashMap<String, String> {
    let mut env = HashMap::new();
    if let Some(loader) = std::env::var_os("OCX_PROOT_LOADER") {
        env.insert(
            "PROOT_LOADER".to_string(),
            loader.to_string_lossy().to_string(),
        );
    }
    if let Some(tmp) = std::env::var_os("OCX_PROOT_TMP_DIR") {
        env.insert(
            "PROOT_TMP_DIR".to_string(),
            tmp.to_string_lossy().to_string(),
        );
    }
    env.insert("PROOT_NO_SECCOMP".to_string(), "1".to_string());
    env
}

#[cfg(test)]
mod ocx_debian_tests {
    use super::*;

    fn fake_rootfs() -> PathBuf {
        let dir = std::env::temp_dir().join(format!("ocx-test-{}", std::process::id()));
        std::fs::create_dir_all(dir.join("root/workspace/deep")).expect("mkdir");
        dir
    }

    #[test]
    fn host_to_guest_translates_workspace_paths() {
        let rootfs = fake_rootfs();
        let host_file = rootfs.join("root/workspace/deep/file.txt");
        assert_eq!(
            host_to_guest(&host_file, &rootfs, "/root/workspace"),
            Some("/root/workspace/deep/file.txt".to_string())
        );
        // Fora do workspace: sem tradução.
        assert_eq!(
            host_to_guest(Path::new("/tmp/x"), &rootfs, "/root/workspace"),
            None
        );
        std::fs::remove_dir_all(&rootfs).ok();
    }

    #[test]
    fn wrap_command_builds_proot_argv() {
        let rootfs = fake_rootfs();
        let runtime = DebianRuntime {
            rootfs: rootfs.clone(),
            proot: PathBuf::from("/data/proot/libproot.so"),
            workspace_guest: "/root/workspace".to_string(),
        };
        let mut env = HashMap::new();
        env.insert("MY_TOOL_VAR".to_string(), "1".to_string());
        env.insert("TMPDIR".to_string(), "/data/app/tmp".to_string()); // host-only
        let (program, argv, cwd, proc_env) = wrap_command_for_debian(
            &runtime,
            PathBuf::from("/bin/bash"),
            vec!["-lc".to_string(), "ls /root/workspace".to_string()],
            &rootfs.join("root/workspace"),
            env,
        );
        assert_eq!(program, PathBuf::from("/data/proot/libproot.so"));
        assert_eq!(
            proc_env.get("PROOT_NO_SECCOMP").map(String::as_str),
            Some("1")
        );
        let (head, guest) = argv.split_at(argv.iter().position(|a| a == "/usr/bin/env").unwrap());
        assert_eq!(
            head,
            vec![
                "--kill-on-exit",
                "--link2symlink",
                "-0",
                "-r",
                rootfs.to_string_lossy().as_ref(),
                "-b",
                "/dev",
                "-b",
                "/proc",
                "-b",
                "/sys",
                "-w",
                "/root/workspace"
            ]
        );
        // env -i contém defaults e a var do tool, sem TMPDIR host.
        // Estrutural: posições relativas a /usr/bin/env e ao programa.
        let env_idx = guest
            .iter()
            .position(|a| a == "/usr/bin/env")
            .expect("env -i no argv");
        let program_idx = guest
            .iter()
            .position(|a| a == "/bin/bash")
            .expect("programa no argv");
        let envs = &guest[env_idx + 2..program_idx];
        assert!(envs.iter().any(|e| e == "MY_TOOL_VAR=1"));
        assert!(envs.iter().any(|e| e == "HOME=/root"));
        assert!(!envs.iter().any(|e| e.starts_with("TMPDIR=/data/app/tmp")));
        assert_eq!(guest[env_idx + 1], "-i");
        assert_eq!(guest[program_idx + 1], "-lc");
        assert_eq!(guest[program_idx + 2], "ls /root/workspace");
        assert_eq!(cwd, rootfs);
        std::fs::remove_dir_all(&rootfs).ok();
    }

    #[test]
    fn debian_runtime_requires_configured_env() {
        // Sem OCX_DEBIAN_ROOTFS/OCX_PROOT no processo de teste: None.
        // SAFETY: thread única do runner de testes; vars de teste ocx_*.
        unsafe {
            std::env::remove_var("OCX_DEBIAN_ROOTFS");
            std::env::remove_var("OCX_PROOT");
        }
        assert!(debian_runtime_from_env().is_none());
    }
}
