# Hedrion studio

Isti Flutter kod radi na Androidu i vebu. Iz korena repozitorijuma prvo pokreni `flutter pub get`.

Pokreni [server](../../README.md), pa iz ovog direktorijuma izaberi platformu.

```powershell
flutter run -d chrome --web-port 8082
flutter run -d <android-device-id>
```

Za drugu adresu dodaj opciju `--dart-define=HEDRION_API_URL=https://api.example.com`. `10.0.2.2` je adresa računara iz Android emulatora. Release koristi HTTPS; debug dozvoljava lokalni HTTP. Za fizički telefon koristi dostupan HTTPS server ili `adb reverse tcp:8080 tcp:8080` sa API adresom `http://localhost:8080`.

Za browser studio port mora odgovarati serverskom `CORS_ORIGINS`; podrazumevani
spisak uključuje `http://localhost:8082`. Za lokalni HTTP podesiti
`SECURE_COOKIES=false` i zadržati `localhost` i u adresi UI-ja i u adresi API-ja.

U **Text to 3D** unesi prompt ili naziv u detaljima i izaberi **Sačuvaj nacrt**. U detaljima modela otvori **Saradnici**, unesi imejl registrovanog kreatora i izaberi **Dodaj**. Saradnik vidi model pod **Podeljeno sa mnom**. Dodavanje i uklanjanje pristupa zahteva vezu. Server zasebno obrađuje zahteve za generisanje i nastavlja posao kada se aplikacija zatvori.

Na Androidu SQLite trajno čuva biblioteku i red za slanje. Naziv, opis i favorit mogu da se menjaju bez mreže. Kada se veza vrati, sinhronizacija se automatski pokreće. Pri konfliktu prikazuje se serverska verzija, a odbijeni predlog ostaje pod **Vidi razlog**. Tokeni se čuvaju u Android zaštićenom skladištu, a veb obnavlja sesiju kroz HttpOnly kolačić servera.

Provere:

```powershell
flutter analyze
flutter test test
```

Za proveru stvarne Android mreže i trajnog skladišta koristi `integration_test/offline_device_test.dart` u tri zasebna pokretanja sa `DEVICE_TEST_PHASE=prepare`, `offline`, `sync`, istim `DEVICE_TEST_EMAIL`/`DEVICE_TEST_PASSWORD` i `HEDRION_API_URL`. Nakon prve faze isključi mrežu emulatora; pre treće je uključi. Ne briši podatke aplikacije između faza. `prepare` registruje zaseban novi test nalog. Opcija `DEVICE_TEST_EXPECT_CONFLICT=true` u poslednjoj fazi proverava konflikt ako je isti model u međuvremenu izmenjen drugim klijentom. Tačne izvršene provere i ograničenja navodi korenski README.
