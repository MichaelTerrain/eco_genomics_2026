setwd("~/Projects/eco_genomics_2026/population_genomics/mydata")

library(tidyverse)
library(ggdist)

OUTDIR <- "/gpfs1/home/m/b/mboconno/Projects/eco_genomics_2026/population_genomics/Homework_2/"
out <- function(name) file.path(OUTDIR, name)   # build output paths

window_size  <- 100000   
min_fraction <- 0.5      
min_variants <- 1       
bin100 <- function(x) floor((x - 1) / window_size) * window_size + 1


meta <- read_csv("sample_metadata.csv", show_col_types = FALSE)

# one latitude per site
sites <- meta %>%
  group_by(Population) %>%
  summarise(Latitude = mean(Latitude))



# 1. NUCLEOTIDE DIVERSITY (pi), all populations


pi_files <- list.files("pi", pattern = "windowed.pi$", full.names = TRUE)

pi_raw <- pi_files %>%
  set_names(str_remove(basename(pi_files), fixed(".windowed.pi"))) %>%
  map_dfr(read_tsv, .id = "Population", show_col_types = FALSE)

raw_width <- pi_raw %>%
  mutate(width = BIN_END - BIN_START + 1) %>%
  count(width, sort = TRUE) %>%
  slice(1) %>%
  pull(width)
cat("Raw pi window size:", raw_width, "bp\n")
stopifnot(window_size %% raw_width == 0, window_size >= raw_width)

min_sub <- ceiling(min_fraction * window_size / raw_width)
cat("Rolling up to", window_size, "bp; need >=", min_sub,
    "of", window_size / raw_width, "sub-windows per window\n")

pi100 <- pi_raw %>%
  mutate(BIN_START = bin100(BIN_START)) %>%
  group_by(Population, CHROM, BIN_START) %>%
  summarise(n_sub = n(), PI = mean(PI, na.rm = TRUE), .groups = "drop") %>%
  filter(n_sub >= min_sub) %>%
  mutate(BIN_END = BIN_START + window_size - 1) %>%
  left_join(sites, by = "Population") %>%
  mutate(Site = fct_reorder(Population, Latitude))

pi_summary <- pi100 %>%
  group_by(Population, Latitude) %>%
  summarise(n_windows = n(),
            mean_pi   = mean(PI),
            median_pi = median(PI),
            .groups = "drop")
print(pi_summary)
write_csv(pi_summary, out("pi_100kb_summary_by_site.csv"))

pi_plot <- ggplot(pi100, aes(Site, PI, fill = Site)) +
  geom_violin(scale = "width", linewidth = 0.5, colour = NA) +
  geom_boxplot(width = 0.15, outlier.shape = NA, linewidth = 0.3) +
  scale_fill_viridis_d(end = 0.9) +
  scale_y_log10() +
  labs(x = "Population",
       y = "log10(Nucleotide diversity, 100 kb windows)") +
  theme_classic() +
  theme(legend.position = "none") +
  coord_flip()

ggsave(out("pi_100kb_by_site.png"), plot = pi_plot, width = 6, height = 6)

# does diversity change with latitude?
pi_lat_plot <- ggplot(pi_summary, aes(Latitude, mean_pi)) +
  geom_point(size = 4, shape = 21, fill = "cadetblue2", stroke = 1.5) +
  labs(x = "Latitude (°N)",
       y = "Mean nucleotide diversity (100 kb windows)") +
  theme_classic()

ggsave(out("pi_100kb_vs_latitude.png"), plot = pi_lat_plot, width = 7, height = 7)


# 2. TAJIMA'S D 

taj_files <- list.files("TajD", pattern = "Tajima.D$", full.names = TRUE)

tajd <- taj_files %>%
  set_names(str_remove(basename(taj_files), fixed(".Tajima.D"))) %>%
  map_dfr(read_tsv, .id = "Population", na = c("", "NA", "nan", "-nan"),
          show_col_types = FALSE) %>%
  filter(N_SNPS >= 5) %>%            # drop windows with too few SNPs
  left_join(sites, by = "Population") %>%
  mutate(Site = fct_reorder(Population, Latitude))

# vcftools 

tajd_width <- tajd %>%
  arrange(Population, CHROM, BIN_START) %>%
  group_by(Population, CHROM) %>%
  mutate(step = BIN_START - lag(BIN_START)) %>%
  ungroup() %>%
  filter(!is.na(step), step > 0) %>%
  count(step, sort = TRUE) %>%
  slice(1) %>%
  pull(step)
cat("Tajima's D window size:", tajd_width, "bp\n")
tajd_summary <- tajd %>%
  group_by(Site) %>%
  summarise(n_windows = n(),
            mean_D    = mean(TajimaD, na.rm = TRUE),
            median_D  = median(TajimaD, na.rm = TRUE))
print(tajd_summary)
write_csv(tajd_summary, out("tajimasD_10kb_summary_by_site.csv"))

tajd_plot <- ggplot(tajd, aes(Site, TajimaD, fill = Site)) +
  geom_hline(yintercept = 0, linetype = "dashed") +
  geom_violin() +
  geom_boxplot(width = 0.15, fill = "white", outlier.shape = NA) +
  scale_fill_viridis_d(end = 0.9) +
  labs(x = "Site", y = "Tajima's D (10 kb windows)") +
  theme_classic() +
  theme(legend.position = "none") +
  coord_flip()

ggsave(out("tajimasD_10kb_by_site.png"), plot = tajd_plot, width = 4, height = 7)


# 3. PI ALONG THE LARGEST SCAFFOLD (all populations, 100 kb)

top_scaffold <- pi100 %>%
  count(CHROM, sort = TRUE) %>%
  slice(1) %>%
  pull(CHROM)

scan_plot <- pi100 %>%
  filter(CHROM == top_scaffold) %>%
  ggplot(aes(BIN_START / 1e6, PI, colour = Site)) +
  geom_line(alpha = 0.3) +
  scale_colour_viridis_d(end = 0.9) +
  labs(x = paste(top_scaffold, "position (Mb)"),
       y = "Nucleotide diversity (100 kb windows)",
       colour = "Site") +
  theme_bw()

ggsave(out("pi_100kb_along_scaffold.png"), plot = scan_plot, width = 12, height = 6)

scan_facet <- scan_plot + facet_wrap(~Site)

ggsave(out("pi_100kb_scaffold_facet.png"), plot = scan_facet, width = 12, height = 6)


# 4. HETEROZYGOSITY individual level


het_files <- list.files("het", pattern = "het$", full.names = TRUE)

het_all <- read_tsv(het_files, id = "file", show_col_types = FALSE) %>%
  rename(ID = INDV, O_HOM = `O(HOM)`, E_HOM = `E(HOM)`) %>%
  mutate(
    Pop = tools::file_path_sans_ext(basename(file)),
    Ho  = (N_SITES - O_HOM) / N_SITES
  ) %>%
  select(-file) %>%
  left_join(meta, by = "ID") %>%
  mutate(Site = fct_reorder(Site, -Latitude))

# raincloud plot of observed heterozygosity
ho_plot <- ggplot(het_all, aes(x = Site, y = Ho, fill = Site)) +
  geom_jitter(width = 0.05, height = 0, shape = 21, stroke = 0.8,
              alpha = 0.6, size = 1.4) +
  geom_boxplot(width = 0.12, fill = "white", outlier.shape = NA, alpha = 0.5,
               position = position_nudge(x = 0.25)) +
  ggdist::stat_halfeye(
    adjust = 0.5, width = 0.6, justification = -0.5,
    .width = 0, point_colour = NA, alpha = 0.7
  ) +
  scale_fill_viridis_d(end = 0.9) +
  coord_flip() +
  labs(x = "", y = "Observed heterozygosity") +
  theme_classic() +
  theme(legend.position = "none")

ggsave(out("Ho_by_site.png"), plot = ho_plot, width = 5, height = 8)

# inbreeding coefficient F
F_plot <- ggplot(het_all, aes(x = Site, y = F, fill = Site)) +
  geom_jitter(width = 0.05, height = 0, shape = 21, stroke = 0.8,
              alpha = 0.6, size = 1.4) +
  geom_boxplot(width = 0.12, fill = "white", outlier.shape = NA, alpha = 0.5,
               position = position_nudge(x = 0.25)) +
  ggdist::stat_halfeye(
    adjust = 0.5, width = 0.6, justification = -0.5,
    .width = 0, point_colour = NA, alpha = 0.7
  ) +
  scale_fill_viridis_d(end = 0.9) +
  coord_flip() +
  labs(x = "", y = "F Coefficient") +
  theme_classic() +
  theme(legend.position = "none")

ggsave(out("F_by_site.png"), plot = F_plot, width = 5, height = 8)



# 5. ASU vs KRU CONTRAST (100 kb windows, pi)


pop_a <- "ASU"
pop_b <- "KRU"

# order the pair by latitude so "north" and "south" labels are correct
lat <- sites %>%
  filter(Population %in% c(pop_a, pop_b)) %>%
  arrange(desc(Latitude))
print(lat)
stopifnot(nrow(lat) == 2)   # stops if a name doesn't match the metadata

north <- lat$Population[1]
south <- lat$Population[2]
cat("North:", north, " South:", south, "\n")

pi_two <- pi100 %>%
  filter(Population %in% c(north, south)) %>%
  select(Population, CHROM, BIN_START, BIN_END, PI) %>%
  mutate(Population = factor(Population, levels = c(north, south)))

print(pi_two %>% count(Population))   # 100 kb windows per population

# genome-wide summary of the two populations
pi_two_summary <- pi_two %>%
  group_by(Population) %>%
  summarise(n_windows = n(),
            mean_pi   = mean(PI, na.rm = TRUE),
            median_pi = median(PI, na.rm = TRUE),
            .groups = "drop")
print(pi_two_summary)
write_csv(pi_two_summary, out("pi_100kb_north_vs_south_summary.csv"))

# one row per 100 kb window, both populations side by side
pi_wide <- pi_two %>%
  pivot_wider(names_from = Population, values_from = PI) %>%
  drop_na(all_of(c(north, south))) %>%
  mutate(delta_pi = .data[[north]] - .data[[south]])

cat("100 kb windows present in both populations:", nrow(pi_wide), "\n")

# paired test across windows
wt <- wilcox.test(pi_wide[[north]], pi_wide[[south]], paired = TRUE)
print(wt)
capture.output(wt, file = out("pi_100kb_north_vs_south_wilcoxon.txt"))

# distribution of pi in the two populations
pi_two_dist <- ggplot(pi_two, aes(Population, PI, fill = Population)) +
  geom_violin(scale = "width", colour = NA) +
  geom_boxplot(width = 0.15, fill = "white", outlier.shape = NA) +
  scale_fill_viridis_d(end = 0.8) +
  labs(x = "", y = "Nucleotide diversity (100 kb windows)") +
  theme_classic() +
  theme(legend.position = "none")

ggsave(out("pi_100kb_north_vs_south_distribution.png"), plot = pi_two_dist,
       width = 5, height = 5)

# genome scan- cumulative position across scaffolds
chrom_offsets <- pi_two %>%
  group_by(CHROM) %>%
  summarise(chrom_len = max(BIN_END), .groups = "drop") %>%
  arrange(CHROM) %>%
  mutate(offset = lag(cumsum(chrom_len), default = 0),
         chrom_index = row_number())

pi_two_gw <- pi_two %>%
  left_join(chrom_offsets, by = "CHROM") %>%
  mutate(pos = (BIN_START + offset) / 1e6)

gw_plot <- ggplot(pi_two_gw, aes(pos, PI, colour = Population)) +
  geom_point(alpha = 0.5, size = 0.8) +
  scale_colour_viridis_d(end = 0.8) +
  labs(x = "Genome position (Mb, scaffolds concatenated)",
       y = "Nucleotide diversity (100 kb windows)") +
  theme_classic()

ggsave(out("pi_100kb_north_vs_south_genome_scan.png"), plot = gw_plot,
       width = 14, height = 5)

# difference in pi along the genome
delta_plot <- pi_wide %>%
  left_join(chrom_offsets, by = "CHROM") %>%
  mutate(pos = (BIN_START + offset) / 1e6,
         colour_grp = factor(chrom_index %% 2)) %>%
  ggplot(aes(pos, delta_pi, colour = colour_grp)) +
  geom_hline(yintercept = 0, linetype = "dashed") +
  geom_point(size = 0.8, alpha = 0.6) +
  scale_colour_manual(values = c("grey30", "steelblue")) +
  labs(x = "Genome position (Mb)",
       y = paste0("pi(", north, ") - pi(", south, "), 100 kb windows")) +
  theme_classic() +
  theme(legend.position = "none")

ggsave(out("pi_100kb_delta_north_minus_south.png"), plot = delta_plot,
       width = 14, height = 5)

# 100 kb windows with the biggest differences top 5% by |delta_pi|
cutoff <- quantile(abs(pi_wide$delta_pi), 0.95)
pi_wide <- pi_wide %>% mutate(top_delta = abs(delta_pi) >= cutoff)
write_csv(filter(pi_wide, top_delta), out("pi_100kb_top5pct_delta_windows.csv"))

# low-diversity 100 kb windows in each population bottom 5% of pi
pi_wide <- pi_wide %>%
  mutate(low_pi_north = .data[[north]] <= quantile(.data[[north]], 0.05),
         low_pi_south = .data[[south]] <= quantile(.data[[south]], 0.05))

# Taijma's D for the same two populations native 10 kb windows
tajd_two <- tajd %>% filter(Population %in% c(north, south))
tajd_two_summary <- tajd_two %>%
  group_by(Population) %>%
  summarise(n_windows = n(),
            mean_D = mean(TajimaD, na.rm = TRUE),
            median_D = median(TajimaD, na.rm = TRUE),
            .groups = "drop")
print(tajd_two_summary)
write_csv(tajd_two_summary, out("tajimasD_10kb_north_vs_south_summary.csv"))



# 6. OVERLAP WITH XtX AND FST OUTLIERS 


fst10 <- read_tsv("fst/ASU_vs_KRU_FST_10kb.windowed.weir.fst",
                  na = c("", "NA", "nan", "-nan"), show_col_types = FALSE)

fst_out10 <- read_tsv("fst/ASU_vs_KRU_FST_10kb_outliers.txt",
                      show_col_types = FALSE) %>%
  filter(N_VARIANTS >= min_variants) %>%
  select(CHROM, BIN_START) %>%
  mutate(fst_outlier10 = TRUE)

fst100 <- fst10 %>%
  left_join(fst_out10, by = c("CHROM", "BIN_START")) %>%
  mutate(fst_outlier10 = replace_na(fst_outlier10, FALSE),
         BIN_START = bin100(BIN_START)) %>%
  group_by(CHROM, BIN_START) %>%
  summarise(fst_100kb = weighted.mean(WEIGHTED_FST, N_VARIANTS, na.rm = TRUE),
            n_fst_outlier_10kb = sum(fst_outlier10),
            FST = any(fst_outlier10),
            .groups = "drop")


xtx_outliers <- read_tsv("Lottia_bp_xtx_outliers.txt", show_col_types = FALSE)


xtx100 <- xtx_outliers %>%
  mutate(BIN_START = bin100(POS)) %>%
  group_by(CHROM, BIN_START) %>%
  summarise(n_xtx_snps = n(), max_XtXst = max(XtXst), .groups = "drop") %>%
  mutate(XtX = TRUE)


pi_wide <- pi_wide %>%
  left_join(xtx100, by = c("CHROM", "BIN_START")) %>%
  left_join(fst100, by = c("CHROM", "BIN_START")) %>%
  mutate(XtX = replace_na(XtX, FALSE),
         FST = replace_na(FST, FALSE),
         any_outlier = XtX | FST)

cat("100 kb windows:", nrow(pi_wide),
    " XtX windows:", sum(pi_wide$XtX),
    " FST windows:", sum(pi_wide$FST),
    " both:", sum(pi_wide$XtX & pi_wide$FST), "\n")

# run a test only if both groups exist (avoids errors with empty groups)
safe_wilcox <- function(x, g) {
  if (length(unique(g)) < 2) return("Test skipped: only one group present")
  wilcox.test(x ~ g)
}
safe_fisher <- function(a, b) {
  if (length(unique(a)) < 2 || length(unique(b)) < 2)
    return("Test skipped: only one group present")
  fisher.test(table(a, b))
}

overlap_summary <- pi_wide %>%
  group_by(XtX, FST) %>%
  summarise(n_windows = n(),
            mean_delta_pi = mean(delta_pi, na.rm = TRUE),
            mean_abs_delta_pi = mean(abs(delta_pi), na.rm = TRUE),
            .groups = "drop")
print(overlap_summary)
write_csv(overlap_summary, out("outlier_overlap_100kb_summary.csv"))

# do outlier windows differ in |delta pi| from other windows?
wt_xtx <- safe_wilcox(abs(pi_wide$delta_pi), pi_wide$XtX)
wt_fst <- safe_wilcox(abs(pi_wide$delta_pi), pi_wide$FST)
print(wt_xtx); print(wt_fst)
capture.output(wt_xtx, wt_fst, file = out("outlier_vs_delta_pi_100kb_tests.txt"))

# are the largest-delta-pi windows enriched for outliers?
top_xtx <- safe_fisher(pi_wide$top_delta, pi_wide$XtX)
top_fst <- safe_fisher(pi_wide$top_delta, pi_wide$FST)
print(top_xtx); print(top_fst)
capture.output(top_xtx, top_fst, file = out("top_delta_100kb_enrichment_tests.txt"))

# are low-diversity windows enriched for outliers? (each population)
low_tests <- list(
  north_low_vs_XtX = safe_fisher(pi_wide$low_pi_north, pi_wide$XtX),
  north_low_vs_FST = safe_fisher(pi_wide$low_pi_north, pi_wide$FST),
  south_low_vs_XtX = safe_fisher(pi_wide$low_pi_south, pi_wide$XtX),
  south_low_vs_FST = safe_fisher(pi_wide$low_pi_south, pi_wide$FST)
)
print(low_tests)
capture.output(low_tests, file = out("low_pi_100kb_enrichment_tests.txt"))

# do XtX and FST outlier windows overlap more than chance?
xtx_fst <- safe_fisher(pi_wide$XtX, pi_wide$FST)
print(xtx_fst)
capture.output(xtx_fst, file = out("xtx_vs_fst_100kb_overlap_test.txt"))

# 100 kb windows flagged by both tests
both <- pi_wide %>% filter(XtX & FST)
write_csv(both, out("windows_100kb_outlier_in_both_XtX_FST.csv"))

# does a bigger pi difference go with higher FST?
sp <- suppressWarnings(
  cor.test(pi_wide$delta_pi, pi_wide$fst_100kb, method = "spearman"))
print(sp)
capture.output(sp, file = out("delta_pi_vs_fst_100kb_spearman.txt"))

dpi_fst <- ggplot(pi_wide, aes(abs(delta_pi), fst_100kb)) +
  geom_point(alpha = 0.4) +
  geom_smooth(method = "lm", colour = "red") +
  labs(x = "|delta pi| (100 kb windows)", y = "Mean FST (100 kb windows)") +
  theme_classic()
ggsave(out("delta_pi_vs_fst_100kb.png"), plot = dpi_fst, width = 6, height = 5)

# genome scan with outlier windows highlighted
pi_outliers_plot <- pi_wide %>%
  left_join(chrom_offsets, by = "CHROM") %>%
  mutate(pos = (BIN_START + offset) / 1e6,
         class = case_when(XtX & FST ~ "XtX + FST",
                           XtX       ~ "XtX only",
                           FST       ~ "FST only",
                           TRUE      ~ "none")) %>%
  ggplot(aes(pos, delta_pi)) +
  geom_hline(yintercept = 0, linetype = "dashed") +
  geom_point(data = . %>% filter(class == "none"),
             colour = "grey70", size = 0.7) +
  geom_point(data = . %>% filter(class != "none"),
             aes(colour = class), size = 2) +
  scale_colour_manual(values = c("XtX only" = "orange",
                                 "FST only" = "steelblue",
                                 "XtX + FST" = "red")) +
  labs(x = "Genome position (Mb)",
       y = paste0("pi(", north, ") - pi(", south, "), 100 kb windows"),
       colour = "Outlier") +
  theme_classic()

ggsave(out("pi_100kb_delta_with_outliers.png"), plot = pi_outliers_plot,
       width = 14, height = 5)

# full 100 kb window table
write_csv(pi_wide, out("pi_100kb_windows_north_south_with_outliers.csv"))

