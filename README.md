# Kalvio Sąmata

Flutter Android programėlė kalviams (`lt.kalviosamata.app`), sukurta su modernia tamsia tema ir lietuviška sąsaja.

## Pagrindinės skiltys
- **Sąmata** – pilnai veikianti sąmatos skaičiuoklė su vietiniu išsaugojimu telefone:
  - Išsaugotų sąmatų sąrašas su data, bendru svoriu (`kg`), galutine kaina (`€`), redagavimu ir ištrynimu.
  - Metalų, skardos, kaltinių elementų ir furnitūros pridėjimas tiesiai iš **Metalai** katalogo (`m`, `m²` arba `vnt.`), automatiškai naudojant naujausias katalogo kainas.
  - Automatiniai skaičiavimai: bendras svoris ir metalo kaina, atraižos (numatyta 10%), cinkavimas (€/kg), dažai / gruntas, suvirinimo medžiagos / diskai ir darbo kaina.
  - **Pjovimo ir pirkimo žiniaraštis (1D optimizavimas – First Fit Decreasing)**: tikslus visų 2D brėžinio detalių (rėmo atkarpų, skirtingo ilgio arkos strypų, juostų po arka, pridėtų metalų) ir paties kalvio lankstomų ornamentų ruošinių išklotinių (`Lankstau pats` / `Perku gatavą` perjungimas su profilio parinkimu) sudėliojimas į 6 m / 3 m / pasirinktinio ilgio strypus (įvertinus pjūvio storį `mm` ir sudūrimo įspėjimus). Du skirtukai: **Pirkimo sąrašas** (su kopijavimu metalo bazei ir perkamais elementais vnt.) bei **Pjovimo schema** (spalvotos strypų juostos su dirbtuvių varnelėmis).
  - **PDF pasiūlymas klientui (3 viename)**: spausdinimui pritaikytas šviesus A4 komercinis PDF dokumentas su tamsiai mėlynais akcentais ir integruotais lietuviškais UTF-8 (`Roboto`) šriftais (`ąčęėįšųūž`, `€`), apjungiantis DI Dizainerio vizualizaciją (JPEG), 2D Blueprint techninį brėžinį ir kainos/sąlygų lentelę (su PVM 21% arba be PVM, tik galutinė kaina arba detalizuotas medžiagų sąrašas), meistro kontaktais iš Nustatymų bei mygtukais **„Siųsti klientui“** ir **„Išsaugoti telefone“**.
- **Metalai** – pilnas 50+ pozicijų kalvio katalogas (7 kategorijos su filtrais ir paieška):
  - Bazinė juodojo metalo kaina (`€/kg`, numatyta `1,30 €/kg`), automatiškai perskaičiuojanti visus „Pagal kg“ metalus.
  - Kiekvienam įrašui rodoma tiek vieneto kaina (`€/m`, `€/m²`, `€/vnt.`), tiek kaina už kilogramą (`€/kg | svoris`).
  - Galimybė redaguoti bet kurį įrašą (perjungti „Pagal kg“ / „Fiksuota kaina“, keisti svorį, kainą, pavadinimą, ištrinti) ir pridėti naujus savo įrašus; visi pakeitimai išsaugomi telefone.
- **DI Foto** – realių nuotraukų (per kamerą) ir DI sukurtų dizainų / eskizų (iš galerijos arba tiesiai iš „DI Dizaineris“) analizė per pasirinktą DI tiekėją (**Google Gemini**, **OpenAI** arba **Anthropic Claude**), tikslus matematinis galutinės kainos sumavimas (`Medžiagų kaina + Darbo kaina`), mygtukas **„Perkelti į sąmatą“** (su automatinėmis `atkarpos` detalėmis) ir mygtukas **„Sukurti 1:1 Blueprint brėžinį“**.
- **DI Dizaineris** – fotorealistinių kalvystės gaminių vizualizacijų (JPEG) kūrimas su pasirenkamu vaizdų generatoriumi Nustatymuose (**Google Gemini (Nano Banana)** arba **FLUX (fal.ai)**), kliento kiemo nuotraukos palaikymu, pilno pločio priartinama peržiūra bei mygtukais **„Išsaugoti JPEG“**, **„Dalintis“**, **„Sukurti 1:1 Blueprint brėžinį“** (pasirinkimas tarp **DI Blueprint (Gemini Nano Banana)** ir **Nemokamo vietinio Blueprint (0 €)** su rėmo apkirpimu, realiu laiku reguliuojamu „Kontūrų ryškumo“ slankikliu, interaktyviais matmenų taškais, **„Piršto liniuote“** milimetrais, prisegamais matmenimis ir išsaugojimu PDF pasiūlymui) ir **„Skaičiuoti kainą (DI Foto)“**.
- **Dizainas** – interaktyvi 2D brėžinių lenta su dviem vaizdo režimais (**„Dirbtuvė“** ir inžineriniu **„Blueprint“** `#0D2B4E` su milimetriniu tinkleliu, matmenimis `mm` ir techniniu štampu), pusiau permatoma fono **„kalke“** (akies mygtukas, `10%–80%` permatomumo slankiklis ir **„+ Kalkė iš galerijos“**), 6 šablonais (įskaitant **„Tuščią lapą“**), laisvu rėmo ir metalų lenkimu, **„+ Juosta po arka“**, 8 vektorinių ornamentų katalogu ir tiksliu vieno mygtuko perkėlimu **„Į sąmatą“**.

## Automatinis APK kūrimas ir atnaujinimai iš GitHub
- Kiekvieną kartą įkėlus kodą į `main` šaką, `.github/workflows/build.yml` sukompiliuoja `.apk` su versija `--build-name=1.0.<run_number> --build-number=<run_number>` ir sukuria atitinkamą GitHub Release (`v1.0.<run_number>`).
- Programėlė visuose ekranuose viršutinėje juostoje rodo savo versiją (`v1.0.x`), paleidimo metu tyliai tikrina GitHub `releases/latest` ir pasiūlo atsisiųsti bei įdiegti naujausią `.apk` tiesiai iš programėlės.
