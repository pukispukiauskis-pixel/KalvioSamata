# Kalvio Sąmata

Flutter Android programėlė kalviams (`lt.kalviosamata.app`), sukurta su modernia tamsia tema ir lietuviška sąsaja.

## Pagrindinės skiltys
- **Sąmata** – sąmatos skaičiuoklė ir greitas naujos sąmatos kūrimas.
- **Metalai** – metalų katalogas su svoriu (`kg/m`) ir kaina (`€/m`).
- **DI Foto** – nuotraukos įkėlimas ir gaminio matmenų (`Plotis (m)`, `Aukštis (m)`) įvedimas.
- **Dizainas** – 2D drobė su tinkleliu, paruošta ornamentų piešimui.

## Automatinis APK kūrimas (GitHub Actions + Obtainium)
Kiekvieną kartą įkėlus kodą į `main` šaką, `.github/workflows/build.yml`:
1. Patikrina ir sukompiliuoja Android diegimo failą (`flutter build apk --release`).
2. Sukuria naują **GitHub Release** su unikalia versija `v1.0.<run_number>` ir prisega `.apk` failą.
