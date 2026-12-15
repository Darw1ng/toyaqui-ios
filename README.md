# Toyaquí para iPhone y iPad

App nativa de [Toyaquí](https://toyaqui.com.mx) (control de asistencia con geocerca GPS y verificación facial). Abre el servicio web dentro de una interfaz nativa y le agrega:

- **Ubicación nativa** (CoreLocation): `navigator.geolocation` pasa por la app, con un solo permiso de iOS, solicitud de ubicación precisa cuando el usuario eligió la aproximada y sin rastreo en segundo plano.
- **Cámara** para la verificación facial sin avisos repetidos en cada checada.
- Comportamiento de app instalada (`display-mode: standalone`): abre en *Entrar* o en la sesión guardada, nunca en la página de presentación.
- Descargas (prenómina en Excel/CSV, constancias PDF, justificantes) con la hoja de compartir.
- Acciones rápidas del ícono (Checar, Historial, Visitas) y ligas `toyaqui://app/...`.
- Kiosko en iPad con la pantalla siempre encendida, pantalla sin conexión, jalar para recargar, barra de estado según el tema.
- Pagos (Stripe) y la página de presentación no se abren en la app (App Store 3.1.1).

## Estructura

```
project.yml               XcodeGen (el .xcodeproj no se versiona)
Toyaqui/                  Código de la app
ToyaquiTests/             Pruebas (enlaces, acciones rápidas, ubicación)
.github/workflows/ios.yml Compila, prueba, firma y sube a TestFlight en una Mac de GitHub
```

## Compilar

En una Mac: `brew install xcodegen && xcodegen generate && open Toyaqui.xcodeproj`.

En GitHub Actions cada push a `main` corre pruebas y compila. Con los secrets `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID` y `ASC_KEY_P8_BASE64` además firma y guarda el `.ipa`.

- Subir a TestFlight a mano: `gh workflow run ios.yml -f subir_a_testflight=true` (versión `1.0.<corrida>`).
- Versión para la tienda: tag `vX.Y.Z` (por ejemplo `git tag v1.0.0 && git push origin v1.0.0`).

El número de compilación es el número de corrida del workflow.
