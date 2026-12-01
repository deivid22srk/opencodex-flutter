// OPENCODEX: compila o shim oficial Dart API DL dentro da nossa cdylib.
//
// dart_api_dl.c precisa ser linkado na biblioteca nativa do plugin para que
// `Dart_InitializeApiDL` (chamada com `NativeApi.initializeApiDLData` vindo
// do Dart) instale os ponteiros de função — inclusive `Dart_PostCObject_DL`,
// que usamos para entregar eventos JSONL ao Dart por um `ReceivePort`.
//
// Fontes vendorizadas de dart-lang/sdk (runtime/include, BSD-3-Clause, tag
// compatível com DART_API_DL_MAJOR_VERSION 2 / MINOR 8): dart_api.h,
// dart_api_dl.h, dart_api_dl.c, dart_version.h, dart_native_api.h,
// internal/dart_api_dl_impl.h — ver LICENSE-DART em native/dart_api/.

fn main() {
    cc::Build::new()
        .file("native/dart_api/dart_api_dl.c")
        .include("native/dart_api")
        .warnings(false)
        .compile("dart_api_dl");
}
