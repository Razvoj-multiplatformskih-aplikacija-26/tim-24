# Hedrion KT3 · Proba odbrane za Skydive

**Zadatak** — Dvoje kreatora priprema svetionik za igru. Ana u studiju vodi projekat, a Boris na terenu proverava materijale. Boris izgubi vezu baš kad treba da zabeleži izmenu. Šta će ostati na telefonu, šta će videti Ana i šta ako se ne slažu?

**Kako koristiti vodič** — Prvo prođi kratku priču. Zatim prođi sve dodatne provere. Za svaku zapiši PASS, FAIL ili NIJE PROVERENO, uređaj, početnu i završnu reviziju i stvarni rezultat. Kod greške sačuvaj snimak ekrana i poslednji uspešan korak. Ne menjaj kôd, tuđe modele ili podatke u bazi radi prolaska testa.

## 1. Priprema pre časa

| Uloga | Gde radi | Prijava |
|---|---|---|
| Ana, vlasnik | [Studio u pregledaču](http://localhost:8082) | `creator1@hedrion.test` |
| Boris, saradnik | Aplikacija Hedrion na Android emulatoru | `creator2@hedrion.test` |
| Moderator | [Backoffice](http://localhost:8083) | `moderator@hedrion.test` |

Lozinka oba lokalna kreatora je `HedrionCreator123!`. Moderator koristi `HedrionModerator123!`. Možeš registrovati i dva nova kreatora. Za svaki novi prolaz izaberi jedinstvenu oznaku, recimo **SK17**, i dodaj je u svaki naziv. Ne diraj postojeći „Timski nacrt svetionika“.

- Otvori [API proveru](http://localhost:8080/health). Očekuj `status` sa vrednošću `ok`. U [javnoj biblioteci](http://localhost:8081) proveri da se privatni nacrt ne pojavi ni nakon deljenja.
- Na ovom računaru koristi `Hedrion_Pixel_6` i aktuelni debug APK. U Android Studiju je ulaz `apps/mobile/lib/main.dart`. Ako sistem traži novu prijavu, obavi je dok ima mreže. Za pokretanje iz čistog klona prati [README](../README.md).
- Pre testa Boris treba da vidi **Povezano**, vreme osvežavanja i **Čeka slanje (0)**. Ako postoje raniji predlozi, sačuvaj ih i upotrebi drugi testni nalog. Ne briši podatke aplikacije.
- Otvori PowerShell u korenu projekta. Sledeće funkcije važe za trenutni terminal. Proveri serijski broj pre bilo kakve promene. Komande za mrežu koristi samo na testnim emulatorima.

```powershell
$adb = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe"
& $adb devices -l
$boris = 'emulator-5554'
$paket = 'rs.hedrion.hedrion_mobile'
function Disconnect-HedrionEmulator($uredjaj) {
  & $adb -s $uredjaj shell cmd connectivity airplane-mode enable
  & $adb -s $uredjaj shell svc wifi disable
  & $adb -s $uredjaj shell svc data disable
}
function Connect-HedrionEmulator($uredjaj) {
  & $adb -s $uredjaj shell cmd connectivity airplane-mode disable
  & $adb -s $uredjaj shell svc wifi enable
  & $adb -s $uredjaj shell svc data enable
}
function Restart-HedrionApp($uredjaj) {
  & $adb -s $uredjaj shell am force-stop $paket
  & $adb -s $uredjaj shell am start -W -n "$paket/.MainActivity"
}
```

## 2. Kratka priča za komisiju · oko pet minuta

### 0:00 — Daj drugom kreatoru stvaran pristup

**Reci** „Kreator može satima da radi na terenu bez veze. Treba mu poslednji katalog da bi proverio model i zapisao korekcije. Moderator može da sačeka mrežu jer pre odluke mora da vidi aktuelnu prijavu.“

1. Ana bira **Text to 3D**, u prompt unosi **Svetionik SK17** i klikne **Sačuvaj nacrt**. Ne pokreći generisanje. Zapiši reviziju 1.
2. Boris osvežava biblioteku i pretražuje SK17. Nema rezultata. Ana otvara **Saradnici**, unosi Borisov imejl i bira **Dodaj**.
3. Boris osvežava **Podeljeno sa mnom** i otvara model. Pokaži vlasnika, **Timski model** i istu reviziju. Boris ima **Uredi detalje**, bez komandi za brisanje i upravljanje saradnicima.

### 0:50 — Izgubi vezu, upiši izmenu i ugasi aplikaciju

1. Pokreni `Disconnect-HedrionEmulator $boris`. Pritisni osvežavanje i sačekaj **Nema veze sa serverom**. Pokaži da se vreme poslednjeg uspešnog osvežavanja nije promenilo. Otvori biblioteku pa detalj modela.
2. Boris kroz **Uredi detalje** menja samo opis u **Crveni krov, ulaz ka moru**. Sačuvaj. Dodirni traku **Čeka slanje (1)** i pokaži predlog. Ana još vidi stari opis.
3. Pokreni `Restart-HedrionApp $boris` dok je mreža isključena. Ponovo pronađi SK17. Pokaži sačuvan opis i jedan zahtev. Odjava i reinstalacija nisu deo ovog koraka.
4. U detaljima pritisni **Proveri teksture**. Pročitaj naziv grafičkog uređaja, maksimalnu dimenziju i podršku za 2K, 4K i 8K. Na vebu pritisni isto dugme. Očekuj objašnjenje da provera nije dostupna i ekran koji nastavlja da radi.

**Reci** „Ekrani čitaju lokalnu SQLite bazu preko Drift toka. Na telefonu se čuva i predlog sa polaznom revizijom i jedinstvenim ključem. Zato zatvaranje procesa ne gubi izmenu. Granicu teksture čitamo lokalno kroz Kotlin i OpenGL ES.“

### 2:10 — Vrati vezu i pokaži jedan upis

Pokreni `Connect-HedrionEmulator $boris`. Ne dodiruj osvežavanje tokom prvog ciklusa. Sačekaj povezivanje i automatsku proveru, koja se pokreće na osam sekundi. Kada red pokaže nulu, Ana osvežava model. Oboje vide **Crveni krov, ulaz ka moru**, reviziju **2** i nema odbijanja. Osveži ponovo. Revizija ostaje 2.

**Reci** „Telefon može poslati zahtev više puta. Server u jednoj transakciji čuva efekat i odgovor za ključ tog korisnika. Vreme upisa određuje server.“

### 2:50 — Napravi sukob sa predvidljivim ishodom

| Redosled | Boris na Androidu | Ana na vebu |
|---|---|---|
| 1 | Isključi mrežu kao ranije. Proveri reviziju 2. | Proveri reviziju 2. |
| 2 | Sačuvaj naziv **Južni svetionik SK17**. Red ima 1 zahtev. | Sačuvaj **Severni svetionik SK17**. Sačekaj reviziju 3. |
| 3 | Vrati mrežu. Otvori **Vidi razlog**. | Osveži detalje. |
| 4 | Pokaži da je odbijeni naziv „Južni“, a važeći „Severni“. | Pokaži isto važeće ime i reviziju 3. |

**Reci** „Prva važeća izmena na serveru pobeđuje. Boris je krenuo od revizije 2 koja više nije aktuelna. Kad bismo svaki zastareli predlog ponovo slali preko nove revizije, mogli bismo da pregazimo Anin rad.“

### 4:10 — Završi uspešnom saradnjom

Boris bira **Označi kao pročitano**, zatim na važećem modelu dopisuje u opis **Svetlo se pali u sumrak**. Ana osvežava. Oboje vide Anin naziv, Borisov dopunjeni opis i reviziju **4**. Sačuvaj ovaj model za dodatne provere. Pristup ukini tek na kraju.

## 3. Dodatne provere koje nastavnik može da izabere

### A · Dva uređaja istovremeno bez mreže · stavka 3

Za ovu proveru pokreni drugi Android emulator ili telefon sa istom verzijom aplikacije. Veb zahteva mrežu. Za fizički telefon obezbedi dostupnu adresu API-ja prema [uputstvu](../apps/mobile/README.md). Za dva emulatora proveri `adb devices -l` i postavi `$ana` na stvarni drugi serijski broj.

1. Ana se prijavi i na drugi Android. Otvori SK17 na oba uređaja, sačekaj prazne redove i zapiši zajedničku reviziju **R**.
2. Izvrši `Disconnect-HedrionEmulator $ana` i `Disconnect-HedrionEmulator $boris`. Oba uređaja moraju prijaviti prekid. Na prvom sačuvaj **Rt SK17**, na drugom **Luka SK17**. Na svakom pokaži po jednu operaciju.
3. Vrati samo Aninu mrežu. Kada je njen red prazan i revizija **R + 1**, vrati Borisovu. Na oba očekuj **Rt SK17** i **R + 1**. Boris vidi odbijeni predlog **Luka SK17**. Restartuj aplikaciju pre potvrde poruke i proveri da poruka ostaje. Zatim je potvrdi.
4. Ponovi sa istim novim nazivom **Zaliv SK17** na oba uređaja. Opis i favorit takođe moraju biti jednaki. Očekuj jedan dodatni broj revizije i nijedno novo odbijanje. Ovo su dva različita ključa sa istom namerom.

Ako nemaš drugi Android, za probu koristi test ispod na izdvojenoj lokalnoj testnoj bazi sa lokalnim provajderom `fake`. Kreira dva nova naloga i nacrt koji ostaju u toj bazi. Prekide simulira u HTTP klijentima. U izveštaju posebno označi da li je urađena i provera sa dva Android uređaja.

```powershell
Push-Location apps/mobile
try {
  flutter test --dart-define=KT3_TEST_API=http://127.0.0.1:8080 tool/kt3_two_devices_test.dart
} finally { Pop-Location }
```

### B · Isti zahtev dvaput · stavka 2

Na lokalnom testnom serveru iz korena pokreni sledeće. Skripta pravi svoj privremeni nacrt i uklanja ga po završetku. Ne koristi plaćeni servis.

```powershell
dart run tool/kt3_smoke.dart http://localhost:8080
docker exec hedrion-kt3-local-postgres-1 psql -U hedrion -d hedrion -c "SELECT command_key, count(*), max(response->'asset'->>'revision') AS revision FROM idempotent_commands WHERE command_key LIKE 'sync:kt3-%' GROUP BY command_key;"
```

Pronađi **tačno ključ ispisan u ovoj probi** sa prefiksom `sync:`. Pokaži isti rezultat za isti zahtev, jedan red, reviziju 2 i odbijanje promenjenog tela pod istim ključem. Stari testovi mogu imati druge ključeve. Ako koristiš drugi Compose projekat, proveri nazive pomoću `docker ps`.

### C · Ugašen server i prekinuto slanje · stavka 4

Radi samo na namenskom lokalnom okruženju kada ostali ne zavise od njega. Zaustavljanjem servera prekidaš rad svim njegovim klijentima. Baza ostaje uključena.

1. Dok Android ima mrežu izvrši `docker stop hedrion-kt3-local-server-1`. Osveži Android i backoffice. Telefon zadržava biblioteku i vreme osvežavanja. Moderator vidi grešku i opciju ponovnog pokušaja. Boris promeni opis, ugasi i pokreni aplikaciju. Zahtev ostaje u redu.
2. Izvrši `docker start hedrion-kt3-local-server-1`. Sačekaj da [health](http://localhost:8080/health) proradi. Potvrdi automatsko slanje i jednu novu reviziju. U backoffice-u ponovi učitavanje.
3. Za kontrolisan prekid usred slanja pripremi još jednu izmenu na Borisu bez mreže. U terminalu privremeno zamrzni API i vrati mrežu telefonu. Dok je API zamrznut, u aplikaciji pritisni **Pokušaj ponovo**. Zahtev čeka odgovor, istekne i ostaje u redu. Sledeća komanda automatski nastavlja API i ako prekineš čekanje.

```powershell
docker pause hedrion-kt3-local-server-1
if ($LASTEXITCODE -ne 0) { throw 'API nije pauziran' }
try {
  Connect-HedrionEmulator $boris
  Start-Sleep -Seconds 25
} finally {
  docker unpause hedrion-kt3-local-server-1
}
```

Posle oporavka proveri red 0 i jednu novu reviziju. Pauza izaziva čekanje odgovora. Za dokaz da je potvrda izgubljena **baš posle upisa** koristi test iz A i pokaži `_Link.send` u [testu dva klijenta](../apps/mobile/tool/kt3_two_devices_test.dart). On prima odgovor stvarnog servera, odbacuje ga i proverava isti ključ posle ponovnog pokretanja.

### D · Odjava bez veze i drugi korisnik · stavke 1 i 4

Boris dok ima vezu napravi zaseban privatni nacrt **Boris privatno SK17**. Ne deli ga. Isključi mrežu, promeni naslov u **Boris neposlato SK17**, proveri red 1 i potvrdi odjavu bez mreže. Vrati vezu i prijavi Anu na istom emulatoru. Ona ne sme videti Borisov privatni nacrt, njegov predlog, red ili obaveštenja. Deljeni svetionik sme da vidi. Odjavi Anu i prijavi Borisa. Potvrdi da se tek sada pojavi novi naziv i red isprazni.

### E · Ukidanje pristupa i konačno odbijanje · stavka 3

Boris bez veze predloži **Stari mol SK17** za deljeni svetionik. Ana na vebu otvara **Saradnici**, uklanja Borisa i potvrđuje. Vrati Borisu vezu. Proveri red 0, nestanak modela i poruku **Model je obrisan ili više nemaš pristup**. Ana i dalje vidi prethodni naziv. Proveri da sledeća dozvoljena izmena na Borisovom privatnom nacrtu prolazi. Odbijeni zahtev ne sme da blokira ostatak reda.

## 4. Gde otvoriti kôd i šta objasniti

| Bodovi | Otvori | Pitanje za obojicu |
|---|---|---|
| 4 · Android i baza | [LiveStudio](../apps/mobile/lib/live_studio.dart), [Drift](../apps/mobile/lib/drift_library.dart), [BLoC](../packages/blocs/lib/blocs.dart) | Kako ekran dobija lokalni snimak i kada se upisuje vreme uspešnog osvežavanja? |
| 5 · Jedan efekat | [Red i slanje](../packages/hedrion_api_client/lib/src/offline.dart), [syncOperation](../services/api/lib/src/service.dart) | Šta ako server potvrdi upis, ali odgovor nikad ne stigne? Zašto ključ mora ostati isti? |
| 3 · Sukob | [`_applyMetadata`](../services/api/lib/src/service.dart), [obaveštenja](../apps/mobile/lib/sync_panel.dart) | Kako razlikujemo isti konačni sadržaj i dve konkurentske verzije? Zašto sat telefona ne odlučuje? |
| 3 · Greške | [HTTP klijent](../packages/hedrion_api_client/lib/src/client.dart), [`_pause` i `_synchronize`](../packages/hedrion_api_client/lib/src/offline.dart) | Šta ostaje u redu pri prekidu, šta pri isteku prijave, a šta kada server konačno odbije izmenu? |
| 5 · Plugin | [Kotlin](../plugins/hedrion_gpu/android/src/main/kotlin/rs/hedrion/gpu/HedrionGpuPlugin.kt), [kanal](../plugins/hedrion_gpu/lib/hedrion_gpu.dart), [port](../packages/domain/lib/src/graphics.dart), [ekran](../apps/mobile/lib/texture_inspector.dart) | Kako vrednost stiže do Fluttera? Šta se prikazuje kada implementacija ili dozvola nisu dostupne? |

**Vežba izmene uživo.** Prođite put novog polja, recimo verzije OpenGL ES. U aktivnom EGL kontekstu pročitajte `GL_VERSION`, dodajte vrednost u mapu metode `textureLimits`, proširite `TextureLimits` i Dart adapter, test kanala i dijalog. Ponovo izgradite i pokrenite Android aplikaciju nakon izmene Kotlina. Proverite i ponašanje na vebu. Komisija bira konkretnu izmenu.

**Ako pitaju za drugi klijent.** Otvori [LiveBackoffice](../apps/backoffice/lib/live_backoffice.dart). Za offline moderaciju trebalo bi lokalno sačuvati snimak prijave, njenu reviziju i odluku sa razlogom, pa na serveru proveriti da li je neko već odlučio. Red za naziv, opis i favorit ne opisuje tu odluku.

**Pre završetka.** Vrati mrežu na svim emulatorima, proveri zdravlje API-ja i red 0. Sačuvaj rezultate proba. Obojica treba da umeju da izvedu svaku proveru, objasne izbor i jednu odbačenu mogućnost. Za pitanja ponovite predavanja 9 i 10. Na odbrani koristite commit sa roka. Detaljnija pravila su u [KT3 vodiču](kt3.md).

| Provera | Rezultat | Dokaz ili greška |
|---|---|---|
| Deljenje i privatnost | | |
| Rad bez mreže i restart | | |
| Povratak mreže i jedna revizija | | |
| Dva offline Androida i različite izmene | | |
| Ista namera na dva uređaja | | |
| Isti ključ dvaput i SQL dokaz | | |
| Ugašen server, prekid i izgubljena potvrda | | |
| Odjava i izolacija korisnika | | |
| Ukidanje pristupa | | |
| Android plugin i veb bez implementacije | | |
| Izmena uživo i objašnjenja oba člana | | |
