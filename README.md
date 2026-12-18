<h1 align="center">
  <img src="figures/banner-air-quality.png" alt="Imputasi MCMC dan Evaluasi Random Forest pada Data Air Quality">
</h1>

Mini Project Pemrograman Statistika · STA2561

[Data dan variabel](#data-dan-variabel) · [Eksplorasi](#eksplorasi-data-sebelum-imputasi) · [Hasil imputasi](#hasil-dan-pembahasan-imputasi) · [Evaluasi](#evaluasi-model)

## Pendahuluan

Proyek ini mempelajari pola nilai hilang pada data **Air Quality** dan membangun model untuk memperkirakan konsentrasi karbon monoksida (CO) per jam. Nilai hilang diisi dengan Markov Chain Monte Carlo (MCMC). Model Random Forest dievaluasi dengan 5-fold cross-validation berbasis blok waktu.

## Latar belakang dan tujuan

Pengukuran dari alat referensi dan sensor dapat kosong pada jam tertentu. Nilai kosong memengaruhi ringkasan data dan ketersediaan masukan bagi model. Proyek ini bertujuan menggambarkan pola tersebut, mengisi nilai yang hilang dan membandingkan tampilan data sebelum serta sesudah imputasi, lalu menilai kemampuan Random Forest memperkirakan CO pada blok waktu yang ditahan.

## Data dan variabel

Analisis memakai **9.357 catatan per jam** dari CSV Air Quality, mencakup **10 Maret 2004 sampai 4 April 2005** menurut stempel waktu pada file. Setiap baris mewakili satu jam pengukuran dari sebuah kota di Italia. [Air Quality, UCI Machine Learning Repository](https://doi.org/10.24432/C59K5F)

| Peran | Variabel |
| --- | --- |
| Target | Konsentrasi CO alat referensi, `CO(GT)` dalam mg/m³ |
| Prediktor sensor | Lima respons sensor, `PT08.S1(CO)` sampai `PT08.S5(O3)` |
| Prediktor cuaca | Suhu (`T`) dan kelembapan relatif (`RH`) |
| Prediktor waktu | Sinus dan kosinus untuk siklus jam serta hari dalam tahun |

`NMHC(GT)` dikeluarkan karena 90,23% nilainya hilang. `C6H6(GT)`, `NOx(GT)`, dan `NO2(GT)` dikeluarkan agar model menggunakan respons sensor dan cuaca sebagai masukan. Kelembapan diwakili oleh `RH`, sehingga `AH` dikeluarkan. `Date` dan `Time` digabung untuk mengurutkan catatan dan membentuk prediktor waktu.

### Pemeriksaan struktur data

Setelah baris dan kolom kosong dibuang, stempel waktu membentuk deret yang berjarak satu jam tanpa duplikasi. Kekosongan CO di dalam deret dapat dihitung sebagai jumlah jam berturut-turut. Statistik deskriptif dan korelasi dihitung dari nilai teramati setelah penanda nilai hilang dikonversi.

### Cuplikan data sebelum imputasi

| Waktu | CO (mg/m³) | Sensor 1 | Suhu (°C) | RH (%) |
| --- | --- | --- | --- | --- |
| 2004-03-10 18:00 | 2,6 | 1.360 | 13,6 | 48,9 |
| 2004-03-10 19:00 | 2,0 | 1.292 | 13,3 | 47,7 |
| 2004-03-10 20:00 | 2,2 | 1.402 | 11,9 | 54,0 |
| 2004-03-10 21:00 | 2,2 | 1.376 | 11,0 | 60,0 |
| 2004-03-10 22:00 | 1,6 | 1.272 | 11,2 | 59,6 |
| 2004-03-10 23:00 | 1,2 | 1.197 | 11,2 | 59,2 |

## Metodologi

1. **Prapemrosesan.** Baca CSV, ubah kode `-200` dan `-200,0` menjadi `NA`, buang baris dan kolom kosong, lalu periksa tipe data, urutan waktu, duplikasi, dan kelengkapan.
2. **Eksplorasi.** Ringkas distribusi dan persentase nilai hilang, buat grafik deret waktu dan boxplot, lalu hitung Spearman dari pasangan pengamatan yang tersedia.
3. **Imputasi MCMC.** Gunakan *data augmentation* dengan model normal multivariat. Estimasi awal diperoleh dengan EM, lalu dua rantai masing-masing menyimpan 25 sampel parameter dengan selang lima iterasi setelah 100 iterasi awal. Nilai pengisi merangkum rata-rata bersyarat dari 50 sampel parameter. CO dimodelkan pada skala log, kemudian dikembalikan ke satuan mg/m³.
4. **Interpolasi linear sebagai pembanding.** Isi setiap variabel menurut waktu dengan garis lurus di antara dua pengamatan terdekat yang mengapit nilai hilang. Jika celah berada di ujung suatu blok, gunakan nilai pengamatan terdekat di blok tersebut.
5. **Random Forest.** Gunakan konfigurasi default `ranger` dan seed yang sama untuk kedua metode pada setiap fold. Kedua metode mengisi prediktor tanpa memasukkan target CO. Model regresi dilatih dengan target CO asli yang teramati.
6. **Validasi.** Tahan satu dari lima blok waktu untuk pengujian. MCMC mempelajari parameter dari empat blok latih, lalu menggunakannya untuk mengisi prediktor uji. Interpolasi mengisi prediktor secara terpisah di tiap blok dengan pengamatan dari dalam blok yang sama. MAE, RMSE, dan R² kedua workflow dihitung pada jam uji dengan CO asli yang sama.

## Eksplorasi data sebelum imputasi

### Statistik deskriptif

| Variabel | N | Rerata | SD | Median | Min. | Maks. |
| --- | --- | --- | --- | --- | --- | --- |
| CO(GT) | 7.674 | 2,15 | 1,45 | 1,80 | 0,10 | 11,90 |
| Sensor 1 | 8.991 | 1.099,83 | 217,08 | 1.063,00 | 647,00 | 2.040,00 |
| Sensor 2 | 8.991 | 939,15 | 266,83 | 909,00 | 383,00 | 2.214,00 |
| Sensor 3 | 8.991 | 835,49 | 256,82 | 806,00 | 322,00 | 2.683,00 |
| Sensor 4 | 8.991 | 1.456,26 | 346,21 | 1.463,00 | 551,00 | 2.775,00 |
| Sensor 5 | 8.991 | 1.022,91 | 398,48 | 963,00 | 221,00 | 2.523,00 |
| Suhu | 8.991 | 18,32 | 8,83 | 17,80 | -1,90 | 44,60 |
| RH | 8.991 | 49,23 | 17,32 | 49,60 | 9,20 | 88,70 |

### Distribusi CO, sensor, dan cuaca

![Delapan histogram pengukuran teramati dengan median tiap variabel](figures/eda-distribusi-variabel.png)

Distribusi CO menceng ke kanan. Rerata **2,15 mg/m³** lebih tinggi dari median **1,80 mg/m³**, dan persentil ke-95 berada di **4,90 mg/m³**. Separuh tengah pengamatan berada pada rentang **1,10–2,90 mg/m³**. Histogram memakai satuan asli setiap variabel, dengan skala yang disesuaikan per panel.

### Kelengkapan variabel

![Diagram batang persentase nilai hilang per variabel sebelum seleksi](figures/eda-kelengkapan-variabel.png)

Sebelum imputasi, **1.683 pengukuran CO (17,99%)** hilang. Lima sensor, suhu, dan RH sama-sama kosong pada **366 jam (3,91%)**. Sebanyak **1.647** dari 1.683 jam yang kehilangan CO masih memiliki seluruh pembacaan sensor dan cuaca.

| Kondisi CO | Sensor dan cuaca lengkap | Sensor dan cuaca kosong |
| --- | ---: | ---: |
| Teramati | 7.344 | 330 |
| Hilang | 1.647 | 36 |

### Pola nilai hilang menurut bulan dan jam

![Heatmap persentase CO hilang untuk tiap kombinasi bulan dan jam pengamatan](figures/eda-pola-co-hilang.png)

Proporsi CO hilang mencapai **47,18% pada Oktober 2004** dan **1,34% pada Februari 2005**. Sepanjang periode, **54,10%** catatan pukul **04.00** kehilangan CO. Jeda terpanjang berlangsung **173 jam berturut-turut**. Persentase tiap sel dihitung terhadap jumlah jam yang tercatat pada kombinasi bulan dan jam tersebut.

### Panjang jeda pengukuran CO

![Jumlah jeda CO dan total jam hilang menurut panjang jeda](figures/eda-panjang-jeda-co.png)

Ada **187 jeda** pengukuran CO. Sebanyak **145** berlangsung satu jam. Sebaliknya, **7 jeda** yang masing-masing melebihi 72 jam mencakup **839 jam**, atau hampir separuh dari semua jam dengan CO hilang. Jeda terpanjang berlangsung dari **13 Oktober 2004 pukul 11.00** sampai **20 Oktober 2004 pukul 15.00**, berdasarkan stempel waktu CSV.

### Perubahan CO sepanjang periode

![Deret median CO harian dan titik median bulanan sepanjang periode pengamatan](figures/eda-tren-co.png)

Median CO teramati sebesar **1,20 mg/m³ pada Agustus 2004** dan **2,50 mg/m³ pada Oktober 2004**. Perbandingan antarbulan perlu dibaca bersamaan dengan grafik kelengkapan karena jumlah CO yang teramati berbeda dari bulan ke bulan.

### Profil CO menurut jam pengamatan

![Median dan rentang antarkuartil CO teramati untuk setiap jam dalam sehari](figures/eda-profil-co-per-jam.png)

Median CO teramati mencapai **2,90 mg/m³ pada pukul 09.00** dan **3,50 mg/m³ pada pukul 19.00**. Pada pukul **04.00 dan 05.00**, mediannya **0,60 mg/m³**. Median pukul 04.00 dihitung dari **179** pengamatan, sedangkan median pukul 19.00 dari **334** pengamatan.

### Heatmap korelasi Spearman

![Heatmap Spearman antara CO, lima respons sensor, suhu, dan kelembapan relatif](figures/heatmap-spearman.png)

Biru kehijauan menunjukkan korelasi positif dan jingga menunjukkan korelasi negatif. Koefisien dihitung dari pasangan pengamatan yang tersedia sebelum imputasi. Di antara prediktor terpilih, Sensor 2 memiliki korelasi positif paling kuat dengan CO (**ρ = 0,927**), sementara Sensor 3 memiliki korelasi negatif paling kuat (**ρ = −0,811**).

### Hubungan prediktor dengan CO

![Diagram sebar CO terhadap Sensor 2, Sensor 3, suhu, dan kelembapan relatif](figures/eda-hubungan-prediktor-co.png)

CO cenderung naik seiring pembacaan Sensor 2 dan turun seiring pembacaan Sensor 3. Pada suhu dan RH, pola monotonnya lebih lemah. Garis jingga menghubungkan median pengamatan dalam sepuluh kelompok nilai prediktor.

## Hasil dan pembahasan imputasi

Pada **36 jam** yang kehilangan CO sekaligus seluruh sensor dan cuaca, estimasi deskriptif bergantung pada fitur siklus waktu. Pada **1.647 jam** lainnya, pembacaan sensor dan cuaca pada jam yang sama tersedia sebagai informasi tambahan.

### Jejak rantai MCMC

![Trace plot parameter rataan log CO untuk dua rantai MCMC setelah burn-in](figures/mcmc-trace-co.png)

Grafik memperlihatkan pergerakan rataan log(CO) dari kedua rantai setelah iterasi awal. Ini merupakan pemeriksaan visual untuk satu parameter model.

### Deret CO teramati dan hasil kedua imputasi

![CO teramati, imputasi MCMC, dan interpolasi linear pada minggu pertama serta jeda terpanjang](figures/banding-imputasi-deret-co.png)

Visualisasi deskriptif menggunakan imputasi pada seluruh deret. Panel atas menampilkan 168 jam pertama, ketika kebanyakan celah yang tampak relatif singkat. Panel bawah memperbesar jeda terpanjang pada Oktober 2004. Pada jeda ini, interpolasi menghubungkan pengukuran di kedua ujung dengan garis lurus, sementara estimasi MCMC berubah seiring informasi sensor, cuaca, dan waktu yang tersedia. Bentuk kurva memperlihatkan perbedaan hasil pengisian, sedangkan konsentrasi CO sebenarnya pada jeda itu tidak teramati.

### Distribusi nilai pengisi

![Boxplot CO teramati serta hasil imputasi MCMC dan interpolasi linear](figures/banding-imputasi-distribusi-co.png)

| Kelompok CO | Jumlah | Q1 | Median | Q3 |
| --- | ---: | ---: | ---: | ---: |
| CO teramati | 7.674 | 1,10 | 1,80 | 2,90 |
| Isian MCMC | 1.683 | 0,86 | 1,33 | 2,07 |
| Isian interpolasi linear | 1.683 | 0,90 | 1,74 | 2,99 |

Semua statistik CO menggunakan mg/m³. Pada **1.683 jam yang sama**, median isian MCMC lebih rendah dan rentang antarkuartilnya lebih sempit daripada interpolasi. Sejumlah estimasi MCMC melampaui maksimum CO teramati (**11,90 mg/m³**). Nilai asli pada jam yang hilang tidak tersedia untuk mengukur galat imputasi secara langsung.

## Evaluasi model

### Rancangan validasi

Target model adalah CO pada jam yang sama dengan pembacaan sensor dan cuaca. Setiap blok waktu ditahan satu kali, lalu prediksinya dikumpulkan dari model yang dilatih pada empat blok lain. Kedua workflow memakai pembagian yang sama. Karena pengisian interpolasi dapat memakai prediktor yang tercatat sebelum dan sesudah celah di dalam blok, hasil ini menggambarkan estimasi pada data historis.

| Fold | Awal blok uji | Akhir blok uji | Jam dalam blok |
| --- | --- | --- | ---: |
| 1 | 10 Mar 2004, 18.00 | 27 Mei 2004, 17.00 | 1.872 |
| 2 | 27 Mei 2004, 18.00 | 13 Agu 2004, 16.00 | 1.871 |
| 3 | 13 Agu 2004, 17.00 | 30 Okt 2004, 15.00 | 1.871 |
| 4 | 30 Okt 2004, 16.00 | 16 Jan 2005, 14.00 | 1.871 |
| 5 | 16 Jan 2005, 15.00 | 4 Apr 2005, 14.00 | 1.872 |

### Metrik dan galat per blok

**MAE** menunjukkan rata-rata besar penyimpangan antara prediksi dan CO aktual. **RMSE** memberi bobot lebih besar pada galat besar. Keduanya menggunakan mg/m³. **R²** merangkum seberapa baik prediksi menjelaskan variasi CO pada data uji.

| Fold | CO teramati | MAE MCMC | RMSE MCMC | R² MCMC | MAE interpolasi | RMSE interpolasi | R² interpolasi |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1.505 | 0,249 | 0,343 | 0,933 | 0,256 | 0,349 | 0,931 |
| 2 | 1.502 | 0,251 | 0,351 | 0,893 | 0,239 | 0,343 | 0,898 |
| 3 | 1.169 | 0,234 | 0,338 | 0,947 | 0,236 | 0,353 | 0,942 |
| 4 | 1.717 | 0,580 | 0,922 | 0,717 | 0,557 | 0,838 | 0,766 |
| 5 | 1.781 | 0,413 | 0,663 | 0,767 | 0,406 | 0,634 | 0,787 |
| **Gabungan** | **7.674** | **0,359** | **0,597** | **0,831** | **0,352** | **0,562** | **0,850** |

![MAE dan RMSE Random Forest dengan MCMC dan interpolasi linear pada lima blok uji](figures/banding-rf-galat-per-fold.png)

Skor gabungan dihitung langsung dari **7.674 prediksi uji per workflow**. MCMC menghasilkan RMSE lebih rendah pada fold 1 dan 3. Interpolasi lebih rendah pada fold 2, 4, dan 5. RMSE kedua metode paling tinggi pada fold 4. Selisih terbesar juga terjadi pada fold tersebut, sekitar **0,083 mg/m³** sebelum pembulatan.

### CO aktual versus prediksi Random Forest

![Dua diagram sebar CO aktual versus prediksi Random Forest setelah MCMC dan interpolasi linear](figures/banding-rf-aktual-prediksi.png)

Kedua panel memakai skala yang sama. Garis putus-putus menunjukkan prediksi yang sama dengan pengukuran. Pada kedua workflow, sejumlah pengamatan CO tinggi berada di bawah garis diagonal, yang menunjukkan prediksi terlalu rendah pada titik tersebut.

### Arah dan sebaran residual

![Boxplot residual Random Forest setelah MCMC dan interpolasi linear di setiap blok uji](figures/banding-rf-residual.png)

Residual dihitung sebagai CO aktual dikurangi prediksi. Median residual fold 4 adalah **+0,295 mg/m³** untuk MCMC dan **+0,272 mg/m³** untuk interpolasi, yang menunjukkan kecenderungan prediksi rendah pada kedua workflow. Pada fold 5, median residual kedua metode negatif (**−0,110** dan **−0,123 mg/m³**).

### Ruang lingkup penilaian

Skor mengukur kinerja Random Forest setelah pengisian prediktor. Selama validasi, blok latih dapat berada sebelum atau sesudah blok uji. Hasilnya berlaku untuk estimasi CO pada blok historis yang ditahan.

## Kesimpulan

Pada evaluasi Random Forest dengan lima blok waktu, **interpolasi linear menghasilkan galat gabungan lebih rendah** dengan MAE **0,352 mg/m³**, RMSE **0,562 mg/m³**, dan R² **0,850**. Workflow MCMC menghasilkan MAE **0,359 mg/m³**, RMSE **0,597 mg/m³**, dan R² **0,831**, dengan RMSE yang lebih rendah pada dua dari lima blok. Pada jeda CO yang panjang, kedua metode memberi bentuk deret yang berbeda. Akurasi nilai pengisi pada jam tersebut belum bisa dipastikan dari data ini.

## Referensi

- Vito, S. (2008). [Air Quality, UCI Machine Learning Repository](https://doi.org/10.24432/C59K5F).
- Wright, M. N., dan Ziegler, A. (2017). [ranger, implementasi Random Forest](https://doi.org/10.18637/jss.v077.i01).

## Tim Penyusun

1. Azzadillah Aulia Ramadhani (M0501261064)
2. Hairatun Hisanun (M0501261016)
3. Wira Adiguna Sutawa (M0501261029)
