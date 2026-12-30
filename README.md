# BoraBeat

App iPhone (iOS 17+) yang main lagu dan sync warna ARMY Bomb ikut beat. Boleh connect banyak lightstick serentak. App peminat, bukan rasmi.

## Pasang

**Ada Mac:** buka `BoraBeat.xcodeproj` dalam Xcode 26 atau lebih baru (Xcode 27 untuk rupa iOS 27), pilih Team sendiri di Signing & Capabilities, sambung iPhone, tekan Run.

**Takde Mac:** upload folder ni ke satu repo GitHub. Tab Actions akan build `BoraBeat.ipa` (tanpa signature). Download, lepas tu install guna Sideloadly atau AltStore dengan Apple ID sendiri.

Dengan Apple ID percuma, app tamat tempoh selepas 7 hari dan kena install semula.

## Guna

1. Tutup app rasmi. Tukar semua lightstick ke mod Bluetooth (kelip biru).
2. Buka BoraBeat, tekan **Connect**. Pilih lightstick satu-satu, atau tekan **Connect semua**. Nak tambah lagi, tekan **Urus**.
3. Pilih tab:
   - **Lagu**: tekan Tambah lagu dan pilih fail sendiri (mp3, m4a, wav, flac). Beat dicari sekali, jadi sync paling tepat.
   - **Setlist**: data beat 23 slot ARIRANG World Tour, tanpa perlu main audio. Tekan **Play beat** bila lagu mula, **Next** untuk lagu seterusnya, dan ketuk **Ketuk ikut beat** untuk selaraskan. Biarkan app terbuka di skrin.
   - **Mic**: tekan Mula dengar, lepas tu main lagu di Spotify, Apple Music atau YouTube ikut speaker.
4. Buka tab **Lampu** untuk gaya, warna, terang dan laras sync.
5. Tekan ikon **Lirik** (kanan atas) untuk lirik yang bergerak ikut lagu. Tekan satu baris untuk lompat ke situ. Dalam Setlist, tekan baris yang tengah dinyanyikan untuk selaraskan dengan konsert.

Lirik tak dibundle dalam app. Bila skrin Lirik dibuka, app hantar tajuk dan artis lagu ke [lrclib.net](https://lrclib.net) dan simpan hasilnya dalam iPhone. Fail `.lrc` sendiri pun boleh diimport.

Kalau lampu masih kelip biru lepas connect (Ver.4), buka **Urus**, tekan menu **…** pada lampu tu dan pilih **Masih kelip biru?** sekali.

Tak pasti lampu mana satu? Pilih **Kelipkan lampu ni** dalam menu yang sama.

Ver.4 dan Ver.3 / SE boleh dicampur. App tak hadkan bilangan, tapi iPhone sendiri ada had sambungan Bluetooth yang bergantung pada model dan peranti lain (contohnya AirPods dan Apple Watch).

## Data setlist

`BoraBeat/Show/ArirangSetlist.json` simpan BPM dan tempoh setiap lagu, dari [songbpm.com](https://songbpm.com/@bts) (versi studio). `cues` tandakan bahagian tanpa vokal, verse dan chorus, dikira dari masa baris lirik di [lrclib.net](https://lrclib.net); lampu berdegup kuat masa chorus, separuh kerap masa verse, dan berombak perlahan masa tiada vokal. Ini bukan data lightstick rasmi dan bukan waveform; versi konsert boleh lain tempo, sebab tu ada butang ketuk.

Setiap lagu ada set lampu sendiri (`light`). Medan `source` tunjuk asal warna: `wiki` = jadual warna konsert di [BTS Wiki](https://bts.fandom.com/wiki/BTS_WORLD_TOUR_'ARIRANG'), `review` = [ulasan konsert Baltimore](https://clutchpoints.com/entertainment/bts-arirang-world-tour-2026-baltimore-show-review), `app` = pilihan sendiri. Rentak (`style`) semuanya pilihan app. Data dari Bora Waves tak digunakan kerana terma laman tu melarangnya.

Kalau fail lagu yang sama ada dalam tab **Lagu**, app guna waveform sebenar dari fail tu (kuat bunyi, bass, beat).

## Lightstick yang disokong

| Versi | Nama Bluetooth |
| --- | --- |
| Ver.4 | `BTS_V4 LS`, `BBOMB-…` |
| Ver.3 / SE | `BTS LIGHTSTICK3`, `BTS LIGHTSTICK_SE`, `multiM` |

Versi lebih lama belum disahkan.

## Status

Kod di-compile oleh GitHub Actions, tapi belum dicuba dengan lightstick sebenar, termasuk sambungan banyak lightstick. Logik beat diuji dengan lagu buatan pada 75 hingga 174 BPM.

## Kredit

Nota protokol Bluetooth: [jjanisheck/army-light](https://github.com/jjanisheck/army-light) (Unlicense, termasuk templat projek Xcode) dan [KarlaMedina97/lightstick-bts-concert-sync](https://github.com/KarlaMedina97/lightstick-bts-concert-sync) (MIT).
