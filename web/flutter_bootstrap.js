{{flutter_js}}
{{flutter_build_config}}

// Ohne Service Worker (in Flutter veraltet): jeder Aufruf holt den aktuellen
// Stand, nginx sorgt mit ETags dafür, dass Unverändertes nicht neu lädt.
_flutter.loader.load({
  config: {
    // Ersatzschriften für Zeichen, die in den eigenen Schriften fehlen, sonst
    // von fonts.gstatic.com (Google). Liegen sie hier nicht, fehlt das
    // Zeichen eben; die IP-Adresse geht nicht an Google.
    fontFallbackBaseUrl: 'fonts/fallback/',
  },
  onEntrypointLoaded: async function (engineInitializer) {
    const appRunner = await engineInitializer.initializeEngine();
    document.getElementById('laden')?.remove();
    await appRunner.runApp();
  },
});
