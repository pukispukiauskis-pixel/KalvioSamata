# Kalvio Sąmata

Flutter Android programėlė kalviams (`lt.kalviosamata.app`), sukurta su modernia tamsia tema ir lietuviška sąsaja.

## Pagrindinės skiltys
- **Sąmata** – pilnai veikianti sąmatos skaičiuoklė su vietiniu išsaugojimu telefone:
  - Išsaugotų sąmatų sąrašas su data, bendru svoriu (`kg`), galutine kaina (`€`), redagavimu ir ištrynimu.
  - Metalų, skardos, kaltinių elementų ir furnitūros pridėjimas tiesiai iš **Metalai** katalogo (`m`, `m²` arba `vnt.`), automatiškai naudojant naujausias katalogo kainas.
  - Automatiniai skaičiavimai: bendras svoris ir metalo kaina, atraižos (numatyta 10%), cinkavimas (€/kg), dažai / gruntas, suvirinimo medžiagos / diskai ir darbo kaina.
- **Metalai** – pilnas 50+ pozicijų kalvio katalogas (7 kategorijos su filtrais ir paieška):
  - Bazinė juodojo metalo kaina (`€/kg`, numatyta `1,30 €/kg`), automatiškai perskaičiuojanti visus „Pagal kg“ metalus.
  - Kiekvienam įrašui rodoma tiek vieneto kaina (`€/m`, `€/m²`, `€/vnt.`), tiek kaina už kilogramą (`€/kg | svoris`).
  - Galimybė redaguoti bet kurį įrašą (perjungti „Pagal kg“ / „Fiksuota kaina“, keisti svorį, kainą, pavadinimą, ištrinti) ir pridėti naujus savo įrašus; visi pakeitimai išsaugomi telefone.
- **DI Foto** – realių nuotraukų (per kamerą) ir DI sukurtų dizainų / eskizų (iš galerijos arba tiesiai iš „DI Dizaineris“) analizė per pasirinktą DI tiekėją (**Google Gemini**, **OpenAI** arba **Anthropic Claude**, konfigūruojamą Nustatymuose), susieta su vartotojo „Metalai“ katalogu, preliminariu svorio, medžiagų ir darbo kainos rėžiu bei vieno mygtuko perkėlimu į „Sąmata“.
- **DI Dizaineris** – fotorealistinių kalvystės gaminių vizualizacijų (JPEG) kūrimas su pasirenkamu vaizdų generatoriumi Nustatymuose (**Google Gemini (Nano Banana)** arba **FLUX (fal.ai)**), gaminio tipo, matmenų, sudėtingumo (*Ekonomiškas / Vidutinis / Prabangus*), aprašymo ir pasirenkamos optimizuotos (*max 1024 px, JPEG 80%*) kliento kiemo nuotraukos palaikymu, pilno pločio priartinama peržiūra bei mygtukais **„Išsaugoti JPEG“**, **„Dalintis“** ir **„Skaičiuoti kainą (DI Foto)“**.
- **Dizainas** – interaktyvi 2D brėžinių lenta su priartinimu, 6 režimais („Dvivėriai vartai“, „Stumdomi (gembiniai) vartai“ su reguliuojama atsvaros uodega, „Varteliai“, „Tvoros segmentas“, „Balkono turėklas“ ir **„Tuščias lapas“** laisvam projektavimui nuo nulio), laisvu rėmo viršaus lenkimu už bet kurios vietos (tempimas pirštu, dvigubas bakstelėjimas papildomam lenkimo taškui, ilgas paspaudimas arba „Ištiesinti“ panaikinimui), mygtuku **„+ Juosta po arka“** (lygiagreti juosta, automatiškai atkartojanti visus rėmo išlinkimus ir tempiama aukštyn/žemyn tarpui reguliuoti), mygtuku **„+ Metalas“** bet kokių profilių dėliojimui ir lenkimui į lanką su tikrojo kreivės ilgio skaičiavimu, 8 vektorinių kalviškų ornamentų katalogu ir tiksliu vieno mygtuko perkėlimu **„Į sąmatą“**.

## Automatinis APK kūrimas ir atnaujinimai iš GitHub
- Kiekvieną kartą įkėlus kodą į `main` šaką, `.github/workflows/build.yml` sukompiliuoja `.apk` su versija `--build-name=1.0.<run_number> --build-number=<run_number>` ir sukuria atitinkamą GitHub Release (`v1.0.<run_number>`).
- Programėlė visuose ekranuose viršutinėje juostoje rodo savo versiją (`v1.0.x`), paleidimo metu tyliai tikrina GitHub `releases/latest` ir pasiūlo atsisiųsti bei įdiegti naujausią `.apk` tiesiai iš programėlės.
