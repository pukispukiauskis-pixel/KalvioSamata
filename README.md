# Kalvio Sąmata

Flutter Android programėlė kalviams (`lt.kalviosamata.app`), sukurta su modernia tamsia tema ir lietuviška sąsaja.

## Pagrindinės skiltys
- **Sąmata** – pilnai veikianti sąmatos skaičiuoklė su vietiniu išsaugojimu telefone:
  - Išsaugotų sąmatų sąrašas su data, bendru svoriu (`kg`), galutine kaina (`€`), redagavimu ir ištrynimu.
  - Metalų pridėjimas tiesiai iš **Metalai** katalogo (metrais arba vienetais).
  - Automatiniai skaičiavimai: bendras svoris ir metalo kaina, atraižos (numatyta 10%), cinkavimas (€/kg), dažai / gruntas, suvirinimo medžiagos / diskai ir darbo kaina.
- **Metalai** – metalų katalogas su svoriu (`kg/m`) ir kaina (`€/m`).
- **DI Foto** – nuotraukos įkėlimas ir gaminio matmenų (`Plotis (m)`, `Aukštis (m)`) įvedimas.
- **Dizainas** – 2D drobė su tinkleliu, paruošta ornamentų piešimui.

## Automatinis APK kūrimas ir atnaujinimai iš GitHub
- Kiekvieną kartą įkėlus kodą į `main` šaką, `.github/workflows/build.yml` sukompiliuoja `.apk` su versija `--build-name=1.0.<run_number> --build-number=<run_number>` ir sukuria atitinkamą GitHub Release (`v1.0.<run_number>`).
- Programėlė visuose ekranuose viršutinėje juostoje rodo savo versiją (`v1.0.x`), paleidimo metu tyliai tikrina GitHub `releases/latest` ir pasiūlo atsisiųsti bei įdiegti naujausią `.apk` tiesiai iš programėlės.
