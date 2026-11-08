# CalorControl – für Eqiva eQ-3 BLE (Native iOS & iPadOS App)

Eine moderne, native iOS- und iPadOS-App zur Steuerung von **eQ-3 / Eqiva Bluetooth Smart Heizkörperthermostaten** (Modellreihe `CC-RT-BLE`).

Entwickelt als stabiler Ersatz für die veraltete Original-App *calor BT*, mit vollständiger Unterstützung für moderne iOS/iPadOS-Versionen, Backup & Restore und sauberem BLE-PIN-Pairing.

---

## Funktionen

- **Zuverlässiges Pairing & Verbindung:** Unterstützt das in neueren Thermostat-Firmwares (ab Version 1.20 / 1.48) geforderte 6-stellige Passkey-Pairing über das native iOS-Systemfenster.
- **Temperatursteuerung:** Präzise Sollwertregelung in 0,5°C-Schritten (von 4,5°C = Aus bis 30,0°C = Ein).
- **Schnellwahl (Presets):** Aus (4,5°C), Eco (17,0°C), Komfort (21,0°C) und Boost / Max (30,0°C).
- **Modus-Umschaltung:** Auto (Zeitprofil), Manuell und Boost-Funktion.
- **Live-Status:** Anzeige der tatsächlichen Ventilöffnung in Prozent (0–100%), Online/Offline-Status, Batterieschwäche-Warnung, Kindersicherung, Fenster-offen-Erkennung und Sommer-/Winterzeit.
- **Sicherung & Wiederherstellung:** Bis zu 10 rollierende Sicherungsstände lokal, in iCloud und per Direktübertragung zwischen iPhone und iPad.
- **Automatische Uhrzeit-Synchronisation:** Bei jedem Verbindungsaufbau gleicht die App automatisch Datum und Uhrzeit mit der internen Thermostatuhr ab.

---

## Projekt öffnen und installieren

### 1. Projekt in Xcode öffnen
1. Navigiere in den Ordner `CalorControl-iOS`.
2. Mache einen Doppelklick auf die Datei **`CalorControl.xcodeproj`**.

### 2. Signing & Team einstellen
1. Klicke links im Projekt-Navigator ganz oben auf die blaue Wurzel **`CalorControl`**.
2. Wähle unter **TARGETS** den Eintrag **`CalorControl`** aus.
3. Wechsle auf den Reiter **Signing & Capabilities**.
4. Wähle bei **Team** deinen Apple Developer Account aus.

### 3. Auf dein iPhone übertragen
1. Verbinde dein iPhone per USB-Kabel (oder WLAN) mit dem Mac.
2. Wähle oben in Xcode dein iPhone als Zielgerät aus.
3. Drücke auf den **Play-Button (Build & Run)** oder drücke `Cmd + R`.
4. *Hinweis beim ersten Start:* Auf dem iPhone unter **Einstellungen > Allgemein > VPN und Geräteverwaltung** dem Entwicklerzertifikat einmalig vertrauen.

---

## So koppelst du ein Thermostat

1. **Bluetooth am iPhone einschalten**.
2. **Kopplungsmodus am Thermostat auslösen:**
   - Halte das große Drehrad am Thermostat ca. 3–5 Sekunden gedrückt, bis im LCD-Display **`PAIR`** oder **`bLE`** erscheint.
   - Drücke das Rad nochmals kurz, bis ein **6-stelliger Zahlencode (PIN)** im Display des Thermostats aufblinkt.
3. **In der App verbinden:**
   - Starte die CalorControl App und tippe beim gefundenen Gerät auf **„Verbinden“**.
   - Nach 1–2 Sekunden zeigt iOS ein Systemfenster: *„Bluetooth-Kopplungsanforderung: Code eingeben“*.
   - Gib dort die 6-stellige PIN vom Display ein und bestätige mit **Koppeln**.
4. Die App liest sofort den aktuellen Status, setzt die Uhrzeit und du kannst das Thermostat steuern!
