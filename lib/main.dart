import 'bootstrap_native.dart'
    if (dart.library.js_interop) 'bootstrap_web.dart'
    as bootstrap;

Future<void> main(List<String> args) => bootstrap.runBootstrap(args);
