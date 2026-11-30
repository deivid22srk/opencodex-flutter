# Assinatura fixa

A partir de **v0.1.2** todos os APKs (release e debug, local e CI) são
assinados com **uma única chave**, versionada no repositório:

| Item | Valor |
| --- | --- |
| Keystore | `android/app/opencodex-release.jks` (PKCS12) |
| Alias | `opencodex` |
| Store/key password | `opencodex-fixed-key` (intencionalmente público) |
| Validade | 10.950 dias (~30 anos) |
| Cert. SHA-256 | `E5:51:91:B5:35:AD:BA:8A:8A:52:B5:3C:92:70:D8:E0:3C:E2:BE:BE:AB:EE:29:48:38:78:DB:4A:CF:6D:A8:A5` |

## Por que a chave é pública?

O objetivo é **estabilidade de assinatura**, não sigilo: com o keystore no
repositório, qualquer build reprodutível (sua máquina, outra máquina, o CI) é
garantidamente assinado com a mesma chave — o Android trata todos os builds
como "o mesmo app", e as atualizações instalam por cima sem desinstalar.
O risco de uma chave pública é que terceiros podem assinar APKs com o mesmo
id de pacote; o Android ainda assim exige que o usuário aceite instalar APKs
fora da loja, e o canal oficial de distribuição deste projeto são os Releases
deste repositório.

## Como o gradle resolve a chave

`android/app/build.gradle.kts` monta a configuração nesta ordem de
precedência:

1. `android/key.properties` (gitignored) — para quem quiser uma chave privada.
2. Keystore versionado `android/app/opencodex-release.jks` (padrão).

Ambos os build types (`debug` e `release`) apontam para a mesma
`signingConfigs.getByName("release")`, então `flutter run`/`flutter build apk`
locais também ficam com a assinatura fixa.

## Regenerar a chave (opcional)

```bash
keytool -genkeypair -v \
  -keystore android/app/opencodex-release.jks -storetype PKCS12 \
  -alias opencodex -keyalg RSA -keysize 2048 -validity 10950 \
  -storepass opencodex-fixed-key -keypass opencodex-fixed-key \
  -dname "CN=OpenCodex, OU=Mobile, O=deivid22srk, L=Sao Paulo, ST=SP, C=BR"
```

Trocar a chave **exige desinstalar** o app anterior (fingerprint diferente) —
por isso a mesma chave deve ser mantida para sempre.

## Verificação

```bash
$ANDROID_HOME/build-tools/<ver>/apksigner verify --print-certs app.apk
```

O CI executa isso a cada build e o fingerprint esperado está fixado no
workflow (`build-apk.yml`, passo "Verify fixed signature").
