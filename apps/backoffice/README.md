# Hedrion moderacija

Jedna Flutter aplikacija za Windows i veb. Posle `flutter pub get` iz korena, iz ovog direktorijuma pokreni:

```powershell
flutter run -d windows
flutter run -d chrome --web-port 8083
```

Prijavi se moderatorskim ili administratorskim nalogom sa [servera](../../README.md). Podrazumevana adresa je `http://localhost:8080`. Za drugi server dodaj opciju `--dart-define=HEDRION_API_URL=https://api.example.com`.

Produkcija koristi HTTPS. Server proverava ulogu, reviziju i sva pravila. U API režimu dostupne su samo podnete prijave; prikazuje se slika konkretne podnete verzije. Odobrenje objavljuje njen snimak, a odbijanje uz razlog zadržava privatni rezultat kreatora. Veb koristi poseban HttpOnly refresh kolačić za backoffice.

Browser port mora odgovarati `CORS_ORIGINS`; podrazumevani spisak uključuje
`http://localhost:8083`. Za lokalni HTTP podesiti `SECURE_COOKIES=false` i koristiti
`localhost` i za browser aplikaciju i za API adresu.

Prečice: strelice gore/dole biraju zapis, `Ctrl+Enter` odobrava, `Ctrl+Backspace` otvara odbijanje uz razlog, `Ctrl+R` osvežava. `Tab` prolazi kroz fokusabilne zapise i akcije; fokus ima vidljiv ljubičasti okvir. Pri sužavanju prozora tabela prelazi u listu i čuva izabrani zapis.

```powershell
flutter analyze
flutter test test
```
