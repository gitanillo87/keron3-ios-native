# Ker0n3 Media — iOS (proyecto nativo SwiftUI)

Este proyecto es una **base nativa iOS (SwiftUI)** preparada para acercarse a la app Android de Ker0n3 Media: catálogo TMDB, búsqueda/listas, fichas, temporadas, fuentes Stremio/Torrentio/Peerflix, resolución por debrid (AllDebrid/Real-Debrid/TorBox) y reproducción con AVPlayer.

> **Importante:** no puedo generar una IPA final idéntica a la app Android ni compilar iOS en este entorno Linux. Este repo deja el proyecto listo para compilar en macOS (local o CI).

## Qué incluye

- SwiftUI app: Inicio, Películas, Series, Mi lista, Ajustes.
- TMDB (API key incluida por defecto, configurable).
- `Resources/listas.json` con los catálogos.
- Fuentes: Torrentio/Peerflix/manifests.
- Debrid: AllDebrid, Real-Debrid, TorBox.
- Reproductor: AVPlayer.
- `project.yml` (XcodeGen) + workflow de GitHub Actions.

## Compilar SIN Mac y GRATIS (opción recomendada)

### Opción A — GitHub Actions (gratis para repos públicos)

1. Crea un repositorio en GitHub (público para minutos gratis más cómodos) y sube esta carpeta.
2. Ve a **Actions** y ejecuta el workflow **Build iOS (unsigned)** (o haz push).
3. Descarga el artifact `Ker0n3Media-unsigned-ipa` (contiene `Ker0n3Media-unsigned.ipa`).

Esto compila en `macos-latest` sin que tengas Mac.

### Opción B — Codemagic / Bitrise (planes gratuitos limitados)

Sube el repo y configura build con XcodeGen + `xcodebuild`. El workflow incluido sirve de referencia.

## Firmar e instalar la IPA (necesario para iPhone real)

La IPA generada por CI va **sin firmar**. Para instalarla en tu iPhone:

- **Con cuenta Apple gratis (Apple ID):** usa **AltStore** o **Sideloadly** (Windows/macOS). La firma dura 7 días y hay que renovar.
- **Con cuenta Apple Developer de pago:** puedes firmar para más tiempo/TestFlight/Ad Hoc.
- **En Linux:** puedes firmar con `zsign` si tienes certificado `.p12` y provisioning profile (requiere cuenta Apple para obtenerlos).

Ejemplo genérico con zsign (cuando tengas cert/profile):

```bash
zsign -k cert.p12 -p PASSWORD -m profile.mobileprovision -o Ker0n3Media-signed.ipa Ker0n3Media-unsigned.ipa
```

## Compilar en un Mac (si consigues acceso)

```bash
brew install xcodegen
xcodegen generate
open Ker0n3Media.xcodeproj
```

Luego en Xcode: selecciona tu Team (Signing & Capabilities) y ejecuta en tu iPhone.

## Limitaciones

- No es un binario 1:1 idéntico a la APK Android; es una reimplementación SwiftUI con la misma lógica/funciones principales.
- AVPlayer en iOS no reproduce todos los formatos que ExoPlayer/Kodi (MKV/AC3/DTS pueden fallar).
- La resolución de magnets depende del proveedor debrid y de la red.
- Necesitas firmar la app para instalarla en un iPhone (Apple lo exige fuera de jailbreak/TrollStore).

## Estructura

- `project.yml` — definición XcodeGen.
- `Ker0n3Media/` — código SwiftUI.
- `Ker0n3Media/Resources/listas.json` — catálogos.
- `.github/workflows/build-ios.yml` — compilación CI en macOS.