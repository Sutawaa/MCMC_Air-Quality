# Mini Project Pemrograman Statistika | STA2561
# Instal sekali: install.packages(c("norm", "ranger", "ggplot2"))
# RStudio: klik Source, lalu pilih AirQualityUCI.csv pada dialog.
# Terminal: Rscript analisis-air-quality.R AirQualityUCI.csv
# Argumen kedua opsional untuk menentukan folder hasil.

library(ggplot2)

argumen <- commandArgs(trailingOnly = TRUE)
file_data <- if (length(argumen) >= 1L) argumen[1] else file.choose()
folder_hasil <- if (length(argumen) >= 2L) argumen[2] else "output/analisis-r"
dir.create(folder_hasil, recursive = TRUE, showWarnings = FALSE)

# 1. Prapemrosesan dan eksplorasi ------------------------------------------

data_awal <- read.table(
  file_data, header = TRUE, sep = ";", dec = ",",
  na.strings = c("", "-200", "-200,0"), check.names = FALSE
)
data <- data_awal[, colSums(!is.na(data_awal)) > 0, drop = FALSE]
data <- data[rowSums(!is.na(data)) > 0, , drop = FALSE]
data$waktu <- as.POSIXct(
  paste(data$Date, data$Time), format = "%d/%m/%Y %H.%M.%S", tz = "UTC"
)
stopifnot(!anyNA(data$waktu), !anyDuplicated(data$waktu))
data <- data[order(data$waktu), ]
stopifnot(all(diff(as.numeric(data$waktu)) == 3600))

angka <- data[vapply(data, is.numeric, logical(1))]
audit <- data.frame(
  Variabel = names(angka),
  Teramati = colSums(!is.na(angka)),
  Hilang = colSums(is.na(angka)),
  Persen_hilang = 100 * colMeans(is.na(angka)),
  row.names = NULL
)
rho <- cor(angka, method = "spearman", use = "pairwise.complete.obs")
print(summary(angka))
print(audit[order(-audit$Persen_hilang), ], row.names = FALSE)

# Pertahankan CO, lima respons sensor, suhu, dan kelembapan relatif.
nama_sensor <- c("PT08.S1(CO)", "PT08.S2(NMHC)", "PT08.S3(NOx)",
                 "PT08.S4(NO2)", "PT08.S5(O3)")
kolom_asli <- c("CO(GT)", nama_sensor, "T", "RH")
data_model <- data[c("waktu", kolom_asli)]
nama_udara <- c("CO", paste0("Sensor_", 1:5), "Suhu", "RH")
names(data_model)[-1] <- nama_udara

jam <- as.integer(format(data_model$waktu, "%H", tz = "UTC"))
hari <- as.integer(format(data_model$waktu, "%j", tz = "UTC"))
data_model$Sin_jam <- sin(2 * pi * jam / 24)
data_model$Cos_jam <- cos(2 * pi * jam / 24)
data_model$Sin_tahun <- sin(2 * pi * hari / 365.25)
data_model$Cos_tahun <- cos(2 * pi * hari / 365.25)
fitur <- setdiff(names(data_model), c("waktu", "CO"))
co_hilang <- is.na(data_model$CO)

# 2. Imputasi deskriptif ---------------------------------------------------

ambil_rantai <- function(ringkasan, awal, seed) {
  norm::rngseed(seed)
  theta <- norm::da.norm(ringkasan, awal, steps = 100)
  sampel <- vector("list", 25)
  for (i in seq_along(sampel)) {
    theta <- norm::da.norm(ringkasan, theta, steps = 5)
    sampel[[i]] <- norm::getparam.norm(ringkasan, theta)
  }
  sampel
}

fit_mcmc <- function(latih, seed = 2561L) {
  ringkasan <- norm::prelim.norm(as.matrix(latih))
  awal <- norm::em.norm(ringkasan, showits = FALSE)
  list(ambil_rantai(ringkasan, awal, seed),
       ambil_rantai(ringkasan, awal, seed + 1L))
}

isi_pola <- function(x, baris, kolom_hilang, sampel) {
  kolom_ada <- setdiff(seq_len(ncol(x)), kolom_hilang)
  x_ada <- x[baris, kolom_ada, drop = FALSE]
  estimasi <- lapply(sampel, function(p) {
    v_ada <- p$sigma[kolom_ada, kolom_ada, drop = FALSE]
    v_silang <- p$sigma[kolom_ada, kolom_hilang, drop = FALSE]
    deviasi <- sweep(x_ada, 2, p$mu[kolom_ada], "-")
    sweep(deviasi %*% solve(v_ada, v_silang), 2, p$mu[kolom_hilang], "+")
  })
  Reduce("+", estimasi) / length(estimasi)
}

isi_mcmc <- function(data_baru, rantai) {
  x <- as.matrix(data_baru)
  hilang <- is.na(x)
  pola <- apply(hilang, 1, paste0, collapse = "")
  sampel <- c(rantai[[1]], rantai[[2]])
  baris_hilang <- which(rowSums(hilang) > 0)
  for (baris in split(baris_hilang, pola[baris_hilang])) {
    kolom <- which(hilang[baris[1], ])
    x[baris, kolom] <- isi_pola(x, baris, kolom, sampel)
  }
  as.data.frame(x)
}

isi_linear <- function(y, waktu) {
  hilang <- is.na(y)
  if (any(hilang)) {
    stopifnot(sum(!hilang) >= 2L)
    y[hilang] <- approx(waktu[!hilang], y[!hilang], xout = waktu[hilang], rule = 2)$y
  }
  y
}

waktu_numerik <- as.numeric(data_model$waktu)
input_imputasi <- data_model[c("CO", fitur)]
stopifnot(all(input_imputasi$CO[!co_hilang] > 0))
input_imputasi$CO <- log(input_imputasi$CO)
rantai_deskriptif <- fit_mcmc(input_imputasi)
data_mcmc <- isi_mcmc(input_imputasi, rantai_deskriptif)
data_mcmc$CO[co_hilang] <- exp(data_mcmc$CO[co_hilang])
data_mcmc$CO[!co_hilang] <- data_model$CO[!co_hilang]
data_linear <- as.data.frame(lapply(data_model[c("CO", fitur)], isi_linear,
                                   waktu = waktu_numerik))
stopifnot(!anyNA(data_mcmc), !anyNA(data_linear))

# 3. Random Forest dan validasi lima blok waktu ---------------------------

fold <- cut(seq_len(nrow(data_model)), breaks = 5, labels = FALSE)
x <- data_model[fitur]
x_linear <- x
for (k in 1:5) {
  baris <- which(fold == k)
  x_linear[baris, ] <- lapply(x[baris, , drop = FALSE], isi_linear,
                              waktu = waktu_numerik[baris])
}

latih_rf <- function(x_latih, y_latih, seed) {
  teramati <- !is.na(y_latih)
  latih <- data.frame(CO = y_latih[teramati], x_latih[teramati, , drop = FALSE])
  ranger::ranger(CO ~ ., data = latih, seed = seed)
}

uji_fold <- function(k) {
  latih <- which(fold != k)
  uji <- which(fold == k & !co_hilang)
  seed <- 2561L + k
  rantai <- fit_mcmc(x[latih, , drop = FALSE], seed)
  model_mcmc <- latih_rf(isi_mcmc(x[latih, , drop = FALSE], rantai),
                        data_model$CO[latih], seed)
  model_linear <- latih_rf(x_linear[latih, , drop = FALSE], data_model$CO[latih], seed)

  pred_mcmc <- predict(model_mcmc, isi_mcmc(x[uji, , drop = FALSE], rantai))$predictions
  pred_linear <- predict(model_linear, x_linear[uji, , drop = FALSE])$predictions
  identitas <- data.frame(Fold = k, Baris = uji, Waktu = data_model$waktu[uji],
                          Aktual = data_model$CO[uji])
  rbind(transform(identitas, Prediksi = pred_mcmc, Imputasi = "MCMC"),
        transform(identitas, Prediksi = pred_linear, Imputasi = "Interpolasi linear"))
}

prediksi_cv <- do.call(rbind, lapply(1:5, uji_fold))
metode <- c("MCMC", "Interpolasi linear")
prediksi_cv$Imputasi <- factor(prediksi_cv$Imputasi, levels = metode)
stopifnot(
  !anyNA(prediksi_cv),
  identical(prediksi_cv$Baris[prediksi_cv$Imputasi == metode[1]],
            prediksi_cv$Baris[prediksi_cv$Imputasi == metode[2]]),
  setequal(prediksi_cv$Baris, which(!co_hilang)),
  !anyDuplicated(prediksi_cv[c("Baris", "Imputasi")])
)

metrik <- function(hasil) {
  galat <- hasil$Aktual - hasil$Prediksi
  c(
    MAE = mean(abs(galat)),
    RMSE = sqrt(mean(galat^2)),
    R2 = 1 - sum(galat^2) / sum((hasil$Aktual - mean(hasil$Aktual))^2)
  )
}

kelompok <- split(prediksi_cv, list(prediksi_cv$Imputasi, prediksi_cv$Fold))
skor_fold <- do.call(rbind, lapply(kelompok, function(hasil) {
  data.frame(Fold = hasil$Fold[1], Imputasi = hasil$Imputasi[1],
             N = nrow(hasil), as.list(metrik(hasil)))
}))
skor_gabungan <- t(vapply(split(prediksi_cv, prediksi_cv$Imputasi), metrik, numeric(3)))
print(skor_fold, row.names = FALSE, digits = 4)
print(skor_gabungan, digits = 4)

# 4. Visualisasi ----------------------------------------------------------

warna <- c("MCMC" = "#006A68", "Interpolasi linear" = "#A44726", "Teramati" = "#183642")
satuan_co <- expression("CO (mg/" * m^3 * ")")
tema <- theme_minimal(base_size = 12) + theme(legend.position = "bottom")

simpan_plot <- function(grafik, nama, tinggi = 5) {
  ggsave(file.path(folder_hasil, paste0(nama, ".png")), grafik + tema,
         width = 9.6, height = tinggi, dpi = 150, bg = "white")
}

grafik_hilang <- ggplot(audit, aes(Persen_hilang, reorder(Variabel, Persen_hilang))) +
  geom_col(fill = warna[["MCMC"]]) +
  labs(title = "Nilai hilang per variabel", x = "Persentase nilai hilang", y = NULL)
simpan_plot(grafik_hilang, "eda-nilai-hilang")

rho_model <- rho[kolom_asli, kolom_asli]
dimnames(rho_model) <- list(nama_udara, nama_udara)
pasangan <- as.data.frame(as.table(rho_model), responseName = "Korelasi")
grafik_spearman <- ggplot(pasangan, aes(Var1, Var2, fill = Korelasi)) +
  geom_tile(colour = "white") +
  geom_text(aes(label = sprintf("%.2f", Korelasi), colour = Korelasi < -.68), size = 3.4) +
  scale_colour_manual(values = c("TRUE" = "white", "FALSE" = "#183642"), guide = "none") +
  scale_fill_gradient2(low = warna[["Interpolasi linear"]], high = "#65B7AA",
                       limits = c(-1, 1), name = "Spearman") +
  scale_y_discrete(limits = rev(nama_udara)) + coord_equal() +
  labs(title = "Korelasi Spearman sebelum imputasi", x = NULL, y = NULL)
simpan_plot(grafik_spearman, "eda-korelasi-spearman", 6)

jam_bulan <- aggregate(
  hilang ~ Jam + Bulan,
  data.frame(hilang = co_hilang, Jam = jam,
             Bulan = format(data_model$waktu, "%Y-%m", tz = "UTC")),
  mean
)
grafik_pola <- ggplot(jam_bulan, aes(Jam, Bulan, fill = 100 * hilang)) +
  geom_tile(colour = "white") +
  scale_y_discrete(limits = rev(sort(unique(jam_bulan$Bulan)))) +
  scale_fill_gradient(low = "#EEF7F3", high = warna[["MCMC"]],
                      limits = c(0, 100), name = "CO hilang (%)") +
  labs(title = "Pola nilai hilang CO menurut bulan dan jam")
simpan_plot(grafik_pola, "eda-pola-co-hilang", 6)

distribusi <- stack(data_model[nama_udara])
names(distribusi) <- c("Nilai", "Variabel")
distribusi <- distribusi[!is.na(distribusi$Nilai), ]
median_variabel <- aggregate(Nilai ~ Variabel, distribusi, median)
grafik_hist <- ggplot(distribusi, aes(Nilai)) +
  geom_histogram(bins = 28, fill = warna[["MCMC"]], colour = "white") +
  geom_vline(data = median_variabel, aes(xintercept = Nilai), linetype = 2,
             colour = warna[["Interpolasi linear"]]) +
  facet_wrap(~ Variabel, scales = "free", ncol = 4) +
  labs(title = "Distribusi variabel teramati", x = "Nilai", y = "Jumlah pengamatan")
simpan_plot(grafik_hist, "eda-distribusi-variabel", 6)

observasi <- data.frame(CO = data_model$CO[!co_hilang], Jam = jam[!co_hilang],
                        Tanggal = as.Date(data_model$waktu[!co_hilang], tz = "UTC"))
median_harian <- aggregate(CO ~ Tanggal, observasi, median)
kalender <- data.frame(Tanggal = seq(min(as.Date(data_model$waktu)),
                                      max(as.Date(data_model$waktu)), by = "day"))
median_harian <- merge(kalender, median_harian, all.x = TRUE)
median_harian$Segmen <- cumsum(is.na(median_harian$CO))
observasi$Bulan <- format(observasi$Tanggal, "%Y-%m")
median_bulanan <- aggregate(CO ~ Bulan, observasi, median)
median_bulanan$Tanggal <- pmax(min(kalender$Tanggal),
                             pmin(max(kalender$Tanggal), as.Date(paste0(median_bulanan$Bulan, "-15"))))
grafik_tren <- ggplot(median_harian, aes(Tanggal, CO)) +
  geom_line(aes(group = Segmen), colour = "#7A9E9C", na.rm = TRUE) +
  geom_line(data = median_bulanan, colour = warna[["Interpolasi linear"]]) +
  geom_point(data = median_bulanan, colour = warna[["Interpolasi linear"]]) +
  labs(title = "Median CO harian dan bulanan", x = "Tanggal", y = satuan_co)
simpan_plot(grafik_tren, "eda-tren-co")

profil <- do.call(rbind, lapply(split(observasi$CO, observasi$Jam), function(co) {
  quantile(co, c(.25, .5, .75), names = FALSE)
}))
profil <- data.frame(Jam = as.integer(rownames(profil)), Q1 = profil[, 1],
                     Median = profil[, 2], Q3 = profil[, 3])
grafik_jam <- ggplot(profil, aes(Jam, Median)) +
  geom_ribbon(aes(ymin = Q1, ymax = Q3), fill = "#BDDFD8") +
  geom_line(colour = warna[["MCMC"]]) + geom_point(colour = warna[["MCMC"]]) +
  labs(title = "Median dan rentang antarkuartil CO menurut jam", y = satuan_co)
simpan_plot(grafik_jam, "eda-profil-co-per-jam")

sebar <- do.call(rbind, lapply(c("Sensor_2", "Sensor_3", "Suhu", "RH"), function(nama) {
  data.frame(Prediktor = nama, Nilai = data_model[[nama]], CO = data_model$CO)
}))
sebar <- sebar[complete.cases(sebar), ]
grafik_sebar <- ggplot(sebar, aes(Nilai, CO)) +
  geom_point(alpha = .18, size = .7, colour = warna[["MCMC"]]) +
  facet_wrap(~ Prediktor, scales = "free_x", ncol = 2) +
  labs(title = "Hubungan prediktor dengan CO", x = "Nilai prediktor", y = satuan_co)
simpan_plot(grafik_sebar, "eda-hubungan-prediktor-co", 6)

periode_co <- function(id, label) {
  nilai <- list(MCMC = data_mcmc$CO[id], "Interpolasi linear" = data_linear$CO[id],
                Teramati = data_model$CO[id])
  do.call(rbind, lapply(names(nilai), function(nama) {
    data.frame(Periode = label, Waktu = data_model$waktu[id], CO = nilai[[nama]], Seri = nama)
  }))
}

jeda <- rle(co_hilang)
panjang_jeda <- jeda$lengths[jeda$values]
kategori_jeda <- cut(panjang_jeda, c(0, 1, 6, 24, 72, Inf),
                     labels = c("1 jam", "2-6 jam", "7-24 jam", "25-72 jam", ">72 jam"))
ringkasan_jeda <- rbind(
  data.frame(Kategori = levels(kategori_jeda), Jumlah = as.integer(table(kategori_jeda)),
             Ukuran = "Jumlah jeda"),
  data.frame(Kategori = levels(kategori_jeda),
             Jumlah = as.numeric(tapply(panjang_jeda, kategori_jeda, sum)),
             Ukuran = "Total jam hilang")
)
ringkasan_jeda$Kategori <- factor(ringkasan_jeda$Kategori, levels = levels(kategori_jeda))
grafik_jeda <- ggplot(ringkasan_jeda, aes(Kategori, Jumlah)) +
  geom_col(fill = warna[["MCMC"]], na.rm = TRUE) +
  facet_wrap(~ Ukuran, scales = "free_y") +
  labs(title = "Panjang jeda pengukuran CO", x = "Durasi jeda")
simpan_plot(grafik_jeda, "eda-panjang-jeda-co")

akhir <- cumsum(jeda$lengths)
i_jeda <- which.max(ifelse(jeda$values, jeda$lengths, 0L))
mulai_jeda <- akhir[i_jeda] - jeda$lengths[i_jeda] + 1L
id_jeda <- seq(max(1L, mulai_jeda - 24L), min(nrow(data_model), akhir[i_jeda] + 24L))
deret <- rbind(periode_co(seq_len(168), "168 jam pertama"),
               periode_co(id_jeda, "Jeda terpanjang"))
deret$Seri <- factor(deret$Seri, levels = c(metode, "Teramati"))
grafik_deret <- ggplot(deret, aes(Waktu, CO, colour = Seri)) +
  geom_line(linewidth = .7, na.rm = TRUE) +
  facet_wrap(~ Periode, ncol = 1, scales = "free_x") +
  scale_colour_manual(values = warna, name = NULL) +
  scale_x_datetime(date_labels = "%d/%m") +
  labs(title = "CO teramati dan hasil kedua imputasi", x = "Waktu", y = satuan_co)
simpan_plot(grafik_deret, "banding-deret-co", 6)

isian <- rbind(
  data.frame(CO = data_model$CO[!co_hilang], Seri = "Teramati"),
  data.frame(CO = data_mcmc$CO[co_hilang], Seri = "MCMC"),
  data.frame(CO = data_linear$CO[co_hilang], Seri = "Interpolasi linear")
)
grafik_isian <- ggplot(isian, aes(CO, Seri, fill = Seri)) +
  geom_boxplot(alpha = .6, outlier.alpha = .3) +
  scale_fill_manual(values = warna, guide = "none") +
  labs(title = "Sebaran CO teramati dan nilai hasil imputasi", x = satuan_co, y = NULL)
simpan_plot(grafik_isian, "banding-distribusi-isian")

jejak <- do.call(rbind, lapply(seq_along(rantai_deskriptif), function(i) {
  rantai <- rantai_deskriptif[[i]]
  data.frame(Iterasi = 100L + 5L * seq_along(rantai),
             Rataan = vapply(rantai, function(p) p$mu[1], numeric(1)),
             Rantai = paste("Rantai", i))
}))
grafik_jejak <- ggplot(jejak, aes(Iterasi, Rataan, colour = Rantai)) +
  geom_line() + geom_point(size = 1.3) +
  labs(title = "Trace plot MCMC", y = "Rataan log(CO)")
simpan_plot(grafik_jejak, "mcmc-trace-co")

grafik_aktual <- ggplot(prediksi_cv, aes(Aktual, Prediksi, colour = Imputasi)) +
  geom_abline(intercept = 0, slope = 1, linetype = 2) +
  geom_point(alpha = .22, size = .8) +
  facet_wrap(~ Imputasi) + coord_equal() +
  scale_colour_manual(values = warna, guide = "none") +
  labs(title = "CO aktual versus prediksi Random Forest",
       x = "CO aktual (mg/m^3)", y = "CO prediksi (mg/m^3)")
simpan_plot(grafik_aktual, "banding-rf-aktual-prediksi")

galat_fold <- rbind(transform(skor_fold, Galat = MAE, Metrik = "MAE"),
                   transform(skor_fold, Galat = RMSE, Metrik = "RMSE"))
grafik_galat <- ggplot(galat_fold, aes(factor(Fold), Galat, fill = Imputasi)) +
  geom_col(position = "dodge") + facet_wrap(~ Metrik) +
  scale_fill_manual(values = warna, name = NULL) +
  labs(title = "Galat Random Forest per fold", x = "Blok uji", y = "Galat (mg/m^3)")
simpan_plot(grafik_galat, "banding-rf-galat")

prediksi_cv$Residual <- prediksi_cv$Aktual - prediksi_cv$Prediksi
grafik_residual <- ggplot(prediksi_cv, aes(factor(Fold), Residual, fill = Imputasi)) +
  geom_hline(yintercept = 0, linetype = 2) +
  geom_boxplot(alpha = .65, outlier.alpha = .22) +
  scale_fill_manual(values = warna, name = NULL) +
  labs(title = "Residual per fold", x = "Blok uji", y = "Aktual dikurangi prediksi (mg/m^3)")
simpan_plot(grafik_residual, "banding-rf-residual")

# 5. Ekspor tabel ---------------------------------------------------------

simpan_tabel <- function(tabel, nama) {
  write.csv(tabel, file.path(folder_hasil, paste0(nama, ".csv")), row.names = FALSE)
}
simpan_tabel(audit, "audit-nilai-hilang")
simpan_tabel(data.frame(Variabel = rownames(rho), rho, check.names = FALSE), "spearman")
simpan_tabel(data.frame(Waktu = data_model$waktu, CO_asli = data_model$CO,
                        CO_MCMC = data_mcmc$CO, CO_interpolasi = data_linear$CO), "imputasi-co")
simpan_tabel(skor_fold, "metrik-per-fold")
simpan_tabel(data.frame(Imputasi = rownames(skor_gabungan), skor_gabungan), "metrik-gabungan")
simpan_tabel(prediksi_cv, "prediksi-uji")
message("Tabel dan grafik tersimpan di ", normalizePath(folder_hasil))
