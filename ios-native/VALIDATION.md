# Daiki Music iOS – criterios de entrega
- Rama/proyecto independiente, referencia a la última versión tvOS estable, no modifica Apple TV ni Windows.
- SwiftUI nativo con TabView + accesorio nativo de iOS 26 en adelante; AVPlayer y MediaPlayer.
- Google OAuth iOS requiere cliente OAuth del bundle firmado. Acceso oficial de solo lectura. No existe API pública de FYP exacto ni audio nativo general de YouTube Music; catálogo y enlaces oficiales no equivalen a reproducción AVPlayer. No extraer audio ni copiar credenciales.
- Audio local o URL expresamente autorizada por el usuario. LRC suministrado por usuario; sin timings inventados.
- Pruebas unitarias de timeline, letras y selección; Apple Music UX, audio de fondo, Island, AirPlay y bloqueo requieren pruebas en iPhone físico.
- Firma gratuita SideStore: emparejamiento inicial cable, VPN local y Wi-Fi, renovación 7 días, no dependiente de HP salvo configuración inicial; no tocar ATVLoadly.
- Entregar solo IPA final validado y tabla de resultados; no declarar cumplido lo no probado.
