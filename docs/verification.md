# Provere projekta

## KT3 · Deljenje modela · 22. 12. 2026.

Provera je pokrenuta sa lokalnim Relic API-jem na portu 18074 i posebnom PostgreSQL bazom bez početnih naloga i modela (`SEED_DEMO_DATA=false`). Dva klijenta registruju zasebne naloge, kreiraju nov nacrt, dodeljuju dozvolu za uređivanje i koriste odvojene Drift baze. [Test dva klijenta](../apps/mobile/tool/kt3_two_devices_test.dart) prošao je dva puta. Pokriva gubitak potvrde, ponovno otvaranje baze, sukob izmena, istu nameru i uklanjanje saradnika dok je bez mreže. Prekid veze je simuliran u HTTP klijentu. U ovoj proveri nisu korišćena dva fizička telefona niti plaćeni GPU.

`dart analyze` je prošao bez nalaza. Prošlo je 146 Dart testova sa PostgreSQL integracijom, 72 testa u Chrome-u, 40 testova studija i 9 testova backoffice-a. Izgrađeni su Android debug APK i obe release veb aplikacije. Gradle je prijavio razliku u verzijama SDK XML formata, a Flutter na vebu upozorenje za CupertinoIcons. Oba klijenta koriste Material ikone. [Testovi ekrana saradnje](../apps/mobile/test/collaborators_test.dart) proveravaju čuvanje nacrta bez generisanja, pristup biblioteci, validaciju imejla, dodavanje, potvrdu uklanjanja i prava saradnika. [Scenario za odbranu](kt3.md#scenario-za-tri-minuta) koristi iste funkcije kao i novi korisnički nalozi.

## KT3 · 12. 12. 2026.

Testni Compose projekat koristio je `.env.example`, PostgreSQL na lokalnom portu 55473, API na 18073 i lokalni fake worker. Uputstvo za redovno pokretanje sa podrazumevanim portovima je u [README-u](../README.md). [Vodič za KT3](kt3.md) sadrži redosled demonstracije i komande za proveru.

| Provera | Rezultat |
|---|---|
| Statička analiza i format | `dart analyze` bez nalaza, 125 Dart fajlova sa ispravnim formatom |
| Dart VM | 145 testova prošlo, uključujući integraciju sa PostgreSQL-om, istovremeno ponavljanje zahteva i sukob dva kreatora |
| Zajednički paketi | Svih 72 testa prošla i u Chrome-u. VM verzija tih testova ulazi u prethodnih 145. |
| Flutter | 38 mobilnih, 9 moderatorskih, 2 testa GPU kanala i 2 testa adaptera za sesije |
| Build | Android debug APK i release veb verzije oba Flutter klijenta |
| Ponavljanje istog zahteva | Dva jednaka odgovora, odbijeno promenjeno telo, jedan red u `idempotent_commands` i jedan prelaz sa revizije 1 na 2 |
| Android emulator | Na `Hedrion_Test` je kanal vratio najveću stranicu teksture od 8192 px. Posle gašenja i otvaranja u avionskom režimu, sesija i model su bili dostupni. Posle sledećeg pokretanja sa mrežom, red je prešao sa jednog zahteva na nulu. PostgreSQL je potvrdio izmenjeni naslov, favorit, reviziju 2 i jedan ključ. |
| Android i sukob | Na istom testnom emulatoru je `tool/test-offline-device.ps1 -WithConflict` pokrenuo tri procesa iz jedne instalacije. Dok je telefon bio bez mreže, druga sesija istog naloga je promenila naslov. Po pokretanju se telefon automatski uskladio sa serverom. Red je prazan, razlog odbijanja je ostao u SQLite-u posle ponovnog otvaranja, a PostgreSQL je potvrdio `revisionConflict` uz reviziju 2. |
| Dve odvojene SQLite baze | `kt3_two_devices_test.dart` je povezao obe sa stvarnim API-jem. Posle izgubljene potvrde ponovljen je isti ključ. Drugi kreator je i posle ponovnog otvaranja baze video razlog odbijanja. Pri istoj nameri revizija je uvećana samo jednom. |

## KT2 provere

### Rezultati od 21.11.2026.

| Provera | Rezultat |
|---|---|
| Statika | Flutter analiza bez nalaza |
| Dart sa PostgreSQL-om | 138 testova prošlo |
| Flutter | 33 mobilna, 8 moderatorskih i 2 testa adaptera za sesije prošla |
| Python worker | 39 testova prošlo |
| Povezani KT2 HTTP tok | 55 provera prošlo nad Relic 1.2.0, PostgreSQL-om i lokalnim fake workerom |
| Podešeni istek sesije | 8 HTTP provera prošlo sa pristupnim rokom od 2 s i ukupnim rokom od 3 s |

Integracioni testovi proveravaju i poslednje mesto u globalnoj kvoti pod istovremenim zahtevima, zabranu izmena tuđih modela i odluka kreatora, zastarelu moderatorsku reviziju, ponovno pokretanje seed-a bez prepisivanja i izolaciju veb sesija. Nova HTTP regresija proverava oblik odgovora za projekte, `If-Match`, filtriranje po vlasniku i ponavljanje stare offline operacije bez duplog upisa. U odgovoru na konflikt ostaju kôd i aktuelna revizija.

Za povezanu proveru korišćen je čist izvoz Git izvora i identična kopija `.env.example`. API je bio na portu 19180, a PostgreSQL na 55435 zbog drugih lokalnih servisa. Compose je podigao sva tri servisa i automatski učitao 16 modela i četiri demo naloga. Provera je obuhvatila GLB i PNG rezultat, odobravanje i odbijanje, osvežavanje drugog klijenta i poruku pri nedostupnom serveru. HTTP proveru pokrenuti nakon PostgreSQL testova kada dele istu bazu, jer obe provere koriste isti transakcioni lock.

### Platformske i prethodne provere

Provera od 20.11. potvrdila je prijavu, osvežavanje i odjavu u oba veb klijenta. Testovi bezbednog skladišta na Android emulatoru i Windowsu prošli su kroz tri odvojena pokretanja i potvrdili obnovu sesije, odjavu i odsustvo odjavljene sesije posle restarta. Pored toga, ranija Android provera sa `tool/test-offline-device.ps1 -WithConflict` pokrila je SQLite outbox bez mreže, restart uređaja i sinhronizaciju sa stvarnim konfliktom revizije.

GitHub Actions za već poslati commit `cf8b29d` je prošao, uključujući Android APK, Windows backoffice i veb buildove. [GitHub Actions](https://github.com/Razvoj-multiplatformskih-aplikacija-26/tim-24/actions/runs/44917891816)

### Proba prethodno izgrađenog APK-a

Na emulatoru `Hedrion_Test` instaliran je debug APK iz commita `cf8b29d`, izgrađen sa granicom 60 i API adresom `http://10.0.2.2:19180`. U ekranu **Projekti** sačuvan je naziv od 45 znakova. Granica je potom promenjena na 40 u izolovanoj kopiji serverskog izvora i ponovo je podignut samo API. Baza, sesija, adresa i instalirani APK ostali su isti.

Isti APK je pri slanju drugog naziva od 45 znakova prikazao „Naziv mora imati od 3 do 40 znakova.“ Direktni HTTP zahtevi za projekat i model vratili su 422, kôd `invalidTitle` i podatke `maxLength: 40` i `actualLength: 45`. Granica u izvornom kodu za predaju je 60. [Koraci za odbranu](kt2-defense.md#izmena-pravila-uživo-i-stara-verzija)

KT2 provere su koristile lokalni fake worker sa stvarnim GLB i PNG fajlovima. Podešavanje i ranija merenja pravih Modal modela su u [Modal dokumentaciji](modal-generation.md). Ove provere nisu trošile GPU kredite.
