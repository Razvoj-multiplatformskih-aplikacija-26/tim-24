# KT3 · Kako Android nastavlja rad bez mreže

## Od prijave do ekrana

`LiveStudio` na Androidu najpre obnavlja identitet iz bezbednog skladišta i proverava apsolutni rok prijave. Važeća lokalna sesija otvara studio bez čekanja na HTTP. Prva prijava i ponovna prijava posle odjave zahtevaju mrežu. Prijava i registracija čekaju najviše 30 sekundi zbog računanja heša lozinke na serveru. Istek pristupnog tokena sam po sebi ne zaključava biblioteku dok traje pravo na obnovu sesije. Opoziv sesije na drugom uređaju telefon otkriva pri sledećem kontaktu sa serverom.

Pregled u **Moj studio** i **detalj modela** dobijaju modele samo kroz `OfflinePersistence.watch()`, `WatchedAssetRepository.watchAssets()` i `AssetBloc`. UI nema rezervnu listu sa HTTP odgovora. Osvežavanje preuzima sve stranice dostupnih modela. Tek posle uspešnog preuzimanja Drift transakcija upisuje promene i UTC vreme osvežavanja. Tok nakon upisa čita dosledan snimak iz SQLite baze. Na vrhu ekrana su stanje veze, lokalno vreme poslednjeg osvežavanja, broj neposlatih izmena i dugme za ponovni pokušaj. Nedostupan API ostavlja poslednje podatke i vreme netaknute. Odgovor da korisnik nema pravo na akciju ima zasebnu poruku.

| Podatak | Gde se čuva i zašto |
|---|---|
| Poslednji modeli | Tabela `models` u privatnoj SQLite bazi aplikacije. Red vezuje prijavljenog korisnika i ID modela za JSON metapodatke, uključujući reviziju, kategoriju, projekat i oznake. |
| Pregledi | Do 32 poslednje učitane slike po nalogu u `previews`, kao BLOB po ID-u fajla. Nedostupna slika ne blokira uređivanje. GLB, istorija poslova, upravljanje projektima, oznake, brisanje, generisanje i objavljivanje traže vezu. |
| Izmene | `outbox` ima zaseban red po zahtevu. Projekcija za prikaz primenjuje izmene preko poslednjeg potvrđenog modela redosledom upisa. `rejections` čuva odbijene predloge i razlog. `refresh_times` čuva vreme osvežavanja. |
| Sesija | Android čuva identitet i tokene preko `SessionStorage`. Lozinka se ne upisuje u lokalnu bazu. |

Pri prelasku sa KT2 na KT3 otvara se ista datoteka `hedrion_offline.db`. Migracija iz verzije 1 prenosi modele i ključeve neposlatih izmena. Stari konflikt postaje pročitljivo obaveštenje, a model dobija serversku verziju.

**Odjava i istek.** Kada nema veze ili postoje neposlate izmene, aplikacija traži potvrdu odjave i objašnjava posledice. Briše sesiju, slike, modele, vreme i obaveštenja. Ostaju samo zahtevi u redu sa identifikatorom njihovog autora. Svaki zahtev sadrži ključ, ID modela, osnovnu reviziju i tri polja potrebna za slanje. Ako udaljena odjava ne uspe, prikazuje se da je odjava lokalna. Ista pravila brisanja važe kada rok sesije istekne, uključujući pokretanje posle isteka. Tek sledeća prijava istog naloga pokreće njegov red. Drugi korisnik može videti prihvaćeni timski model ako je saradnik, ali ne i tuđe neposlate predloge.

## Kada red ponavlja zahtev

1. Validan naziv, opis i favorit zapisuju se kao jedna celina na telefonu pre slanja. Za svaki upis `OfflineAssetRepository.updateAsset` stvara nasumičan ključ od 24 bajta. Vrednosti ostaju nepromenjene i kad se model ponovo uređuje. Naredna izmena dobija drugi ključ i oslanja se na očekivanu reviziju prethodne.
2. Slanje se pokreće pri otvaranju studija, povratku u aplikaciju, posle izmene dok je server dostupan i na svakih osam sekundi dok aplikacija radi. Dugme za osvežavanje pokreće isti postupak. Istovremeni pozivi dele jedan aktivni ciklus. Ugašena aplikacija nastavlja po pokretanju. Telefon proverava dostupnost API-ja, jer i uz aktivan Wi-Fi server može biti ugašen.
3. `POST /api/v1/sync/operations` nosi jednu operaciju, sa istim `clientOperationId` i `Idempotency-Key`. Prekid, istek osam sekundi za zahtev sinhronizacije, HTTP 408, 429 na ovoj ruti i 5xx ostavljaju zahtev za sledeći ciklus. Nema ograničenja broja pokušaja. Prenos fajlova i GPU poslovi ne ulaze u ovaj red, jer troše zajedničku kvotu.
4. Kod 401 klijent jednom pokušava obnovu tokena. Ako je prijava istekla, red miruje do nove prijave istog naloga. Konačan poslovni odgovor uklanja zahtev iz reda. Ako je potvrda izgubljena ili telefon ugašen usred slanja, naredni pokušaj šalje isto telo i ključ. Isti postupak važi ako baza ne može da sačuva potvrdu zbog punog diska. Ekran tada prijavljuje problem sa lokalnim skladištem.
5. Server unutar iste PostgreSQL transakcije proverava ključ, pravo pristupa i reviziju, primenjuje izmenu i pamti ishod u `idempotent_commands`. Ključ je vezan za autora i operaciju. Čuva se bez automatskog isteka. Jednako telo vraća memorisani rezultat čak i nakon kasnijih izmena. Drugačije telo vraća `idempotencyConflict`. Vreme promene postavlja server u UTC-u.

## Sukob i odbijanje

**Prva važeća izmena pobeđuje.** Dva uređaja mogu poći od revizije 4. Ako Ana prva sačuva „Severni svetionik“, server upisuje reviziju 5. Borisov predlog „Južni svetionik“ sa revizijom 4 se odbija. Poredak određuje transakcija na serveru. Satovi telefona nisu pouzdani za poređenje. Ako oba pošalju isti konačni naziv nakon uklanjanja spoljnih razmaka, isti opis i isti favorit, drugi dobija uspeh sa revizijom 5. Nema drugog upisa. Različite kombinacije ovih polja smatraju se različitim verzijama istog predloga.

Vlasnik iz detalja modela otvara **Saradnici** i dodaje aktivnog kreatora preko imejla. Pristup važi odmah i samo za odabrani model. Aplikacija ne šalje mejl. Saradnik nakon osvežavanja vidi model pod **Podeljeno sa mnom** i može da menja naziv, opis i timski favorit. Projekti, privatni fajlovi, brisanje, generisanje i objavljivanje ostaju pod kontrolom vlasnika.

Dodavanje i uklanjanje pristupa zahtevaju mrežu. Server svaku novu izmenu proverava prema tabeli `asset_editors`. Kada vlasnik ukloni saradnika dok je njegov telefon bez veze, na telefonu je do sledeće sinhronizacije dostupan poslednji lokalni snimak. Server odbija neposlatu izmenu, a telefon uklanja model i zadržava obaveštenje. Promena liste saradnika ne menja reviziju sadržaja.

Pri odbijanju transakcija na uređaju uklanja zahtev i njegove zavisne predloge za isti model. Zavisni predlog ne sme slučajno da prepiše pobednika zato što se broj njegove očekivane revizije poklopio sa prihvaćenom revizijom. Svaki predlog ostaje u obaveštenjima do potvrde. Za druge modele red nastavlja rad. Ekran prikazuje važeći model ili ga uklanja ako više nije dostupan. Dodir na **Vidi razlog** prikazuje odbijeni naziv, opis, favorit i razlog sa bilo kog ekrana studija, i posle restarta. Korisnik može prekopirati tekst, potvrditi obaveštenje i napraviti novu izmenu na aktuelnoj reviziji. Ponovljeno slepo slanje odbijenog zahteva bi pregazilo tuđi rad.

## Provera za odbranu

[Skydive · kompletan scenario, komande i tabela rezultata](kt3-skydive.md)

### Scenario za tri minuta

Dva kreatora pripremaju svetionik za istu scenu. Ana je vlasnik modela, a Boris na terenu dopunjava katalog. Koristite dva Android uređaja i dva registrovana naloga. Možete upotrebiti i dva kreatorska naloga iz [README-a](../README.md).

1. **Pokažite kako počinje saradnja.** Ana bira **Text to 3D**, u prompt piše „Svetionik na grebenu“ i pritiska **Sačuvaj nacrt**. Boris osvežava biblioteku i još ne vidi nacrt. Ana otvara **Saradnici**, unosi Borisov imejl i bira **Dodaj**. Boris osvežava **Podeljeno sa mnom** i otvara isti model. Pokažite ime vlasnika i istu reviziju na oba uređaja.
2. **Sačuvajte rad bez mreže.** Isključite mrežu Borisu, osvežite biblioteku i pokažite vreme poslednje sinhronizacije. Boris kroz **Uredi detalje** menja naziv u „Južni svetionik“. Pokažite **Čeka slanje**. Zatvorite aplikaciju i otvorite je ponovo dok nema veze. Izmena je i dalje tu.
3. **Izazovite sukob sa poznatim ishodom.** Ana sa vezom menja naziv u „Severni svetionik“. Sačekajte potvrdu na njenom uređaju. Vratite Borisu mrežu i otvorite **Vidi razlog**. Uporedite njegov odbijeni predlog sa sačuvanim nazivom. Objasnite da server proverava reviziju i da bi automatsko ponovno slanje preko nove revizije pregazilo Aninu izmenu.
4. **Pokažite uspešnu saradnju.** Boris potvrđuje obaveštenje i dopisuje „Crveni krov, ulaz okrenut ka moru“ u opis trenutne verzije. Ana osvežava i vidi i svoj naziv i Borisov opis. Zatim uklanja Borisa iz **Saradnici**. Na njegovom uređaju osvežite biblioteku i pokažite da je model uklonjen.

Za dodatnu proveru ponovite treći korak sa istim predlogom na oba uređaja. Drugo slanje ne menja reviziju i nema odbijanja.

### Tehničke provere

**Jedan efekat.** Sledeća provera pravi privremeni nacrt, šalje istu operaciju dvaput, pokušava drugo telo sa istim ključem, proverava reviziju i uklanja probni nacrt. Ne pokreće generisanje.

```powershell
dart run tool/kt3_smoke.dart http://localhost:8080
docker compose exec postgres psql -U hedrion -d hedrion -c "SELECT command_key, count(*), max(response->'asset'->>'revision') AS revision FROM idempotent_commands WHERE command_key LIKE 'sync:kt3-%' GROUP BY command_key;"
```

Uz ispisani ključ očekuju se jedan red i revizija 2. Za prekid baš posle serverskog upisa test `lost response` iz `packages/hedrion_api_client/test/offline_test.dart` simulira izgubljenu potvrdu i proverava sadržaj narednog pokušaja. Za prekid na uređaju pokrenuti [tri faze Android testa](demo.md#javni-veb-i-offline-tok) na namenskom test emulatoru. Skripta instalira jedan debug APK i između faza zaustavlja samo proces. Pri poslednjem pokretanju čeka automatsko slanje i ponovo otvara bazu da proveri ishod. Opcija `-WithConflict` dodaje izmenu iz druge sesije istog naloga. Za dva različita korisnika koristiti timski nacrt ili PostgreSQL test `KT3: two creators converge`.

**Dva klijenta i izgubljena potvrda.** Na zasebnom lokalnom API-ju sa `GENERATION_PROVIDER=fake` test registruje dva nova korisnika, kreira nacrt i dodeljuje pristup preko API-ja. Radi i sa `SEED_DEMO_DATA=false`. Koristi dva HTTP klijenta i dve zasebne SQLite datoteke. Prekid mreže simulira u transportu. Proverava gubitak potvrde posle upisa, ponovno otvaranje baza, sukob različitih naziva i isti predlog na oba uređaja. Svaka runda povećava reviziju samo jednom. Na kraju proverava odbijanje neposlate izmene posle ukidanja pristupa. Nalozi i nacrt ostaju u testnoj bazi.

```powershell
Push-Location apps/mobile
try {
  flutter test --dart-define=KT3_TEST_API=http://127.0.0.1:8080 tool/kt3_two_devices_test.dart
} finally { Pop-Location }
```

**Testovi zajedničkih paketa.** Posle `flutter pub get` iz korena, za svaki paket pokrenuti testove u njegovom direktorijumu da bi testni server pravilno razrešio putanju do `packages/test/dart.js`.

```powershell
foreach ($pkg in 'domain','hedrion_contract','hedrion_mapping','blocs','hedrion_api_client') {
  Push-Location "packages/$pkg"
  try {
    dart test
    if ($LASTEXITCODE) { throw "VM $pkg" }
    dart test -p chrome
    if ($LASTEXITCODE) { throw "Chrome $pkg" }
  } finally { Pop-Location }
}
```

PostgreSQL testovi koriste `TEST_DATABASE_URL` i privremenu šemu. U `apps/mobile` pokrenuti `flutter test` za stvarnu datoteku SQLite, migraciju i ekrane, u `plugins/hedrion_gpu` za ugovor kanala. Za proveru hardvera otvoriti detalj 3D modela na Androidu.

## Plugin i tačke izmene uživo

`GraphicsProbe` u `packages/domain/lib/src/graphics.dart` je port. `plugins/hedrion_gpu/lib/hedrion_gpu.dart` je jedino mesto koje u Dartu poznaje kanal `rs.hedrion/gpu` i metodu `textureLimits`. Kotlin adapter `HedrionGpuPlugin.kt` na pozadinskom redu pravi mali EGL pbuffer, čita stvarni `GL_RENDERER` i `GL_MAX_TEXTURE_SIZE` i oslobađa resurse. U detalju **Proveri teksture** pokazuje koje dimenzije 2K, 4K i 8K grafički drajver prihvata. Dimenzija sama ne garantuje da će za složenu scenu biti dovoljno memorije. Čitanje ovih granica ne zahteva Android dozvolu. Ako pristup ipak bude odbijen, veza nedostaje ili poziv ne uspe, `texture_inspector.dart` prikazuje objašnjenje. Pregledač koristi isti ekran bez Android implementacije.

Za dodavanje još jednog ograničenja krenuti od `HedrionGpuPlugin.textureLimits`, pa izmeniti `TextureLimits`, Dart adapter, test kanala i `TextureInspector`. Za novu privremenu grešku proveriti `HedrionApiClient.request` i `OfflineAssetRepository._pause`. Za promenu pravila sukoba izmeniti `HedrionService._applyMetadata` i PostgreSQL test. Da je odabran desktop, u `LiveBackoffice` bi se dodao lokalni adapter za prijave i odluke moderatora, sa izolacijom po nalogu i timskom redu. Trenutni red za tri polja modela ne sadrži razlog odbijanja ni reviziju prijave potrebne za takav posao.
