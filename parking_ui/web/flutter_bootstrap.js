{{flutter_js}}
{{flutter_build_config}}

// URL baru untuk kode aplikasi setiap kali launcher menyajikan build baru.
const workerVersion = {{flutter_service_worker_version}};
const buildId = new URLSearchParams(location.search).get('build') || workerVersion;
for (const build of _flutter.buildConfig.builds) {
  if (buildId && build.mainJsPath) {
    const script = new URL(build.mainJsPath, document.baseURI);
    script.searchParams.set('build', buildId);
    build.mainJsPath = script.href;
  }
}

_flutter.loader.load({
  config: {canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href},
  serviceWorkerSettings: {serviceWorkerVersion: workerVersion},
});
