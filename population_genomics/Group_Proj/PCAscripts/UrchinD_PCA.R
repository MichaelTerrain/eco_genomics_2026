library(tidyverse)
library(patchwork) 
setwd("~/Projects/eco_genomics_2026/population_genomics/Group_Proj")  

OUTDIR <- "~/Projects/eco_genomics_2026/population_genomics/Group_Proj/PCAout"

##################################
# UrchinD_02: read PCA
##################################
pca <- read_table("UrchinD_02.eigenvec", col_names = FALSE)
eigenval <- scan("UrchinD_02.eigenval")

pca <- pca[, -2]
names(pca)[1] <- "ID"
names(pca)[2:ncol(pca)] <- paste0("PC", 1:(ncol(pca) - 1))


pca <- pca %>% mutate(ID = basename(ID))

# percentage variance explained
pve <- data.frame(PC = seq_along(eigenval),
                  pve = eigenval / sum(eigenval) * 100)

pve_plot <- ggplot(pve, aes(PC, pve)) +
  geom_col(fill = "grey30") +
  scale_x_continuous(breaks = pve$PC) +
  labs(x = "Principal component", y = "Percentage variance explained") +
  theme_bw(base_size = 14)
pve_plot

ggsave(pve_plot, file = paste0(OUTDIR, "/UrchinD_variance_02.png"),
       width = 6, height = 4, dpi = 300)

##################################
# Metadata: one row per site
##################################
sitecoords <- read_csv("biooracleupdated.csv", col_names = TRUE,
                       show_col_types = FALSE) %>%
  rename(Site = location) %>%
  group_by(Site) %>%
  summarise(lat_deg = mean(latitude),
            lon_deg = mean(longitude),
            .groups = "drop")

meta <- read_table("samplelistSP.txt", col_names = FALSE) %>%
  rename(ID = X1, Site = X2) %>%
  mutate(ID = basename(ID))

# join: one row per sample, no duplication
pca <- pca %>%
  left_join(meta, by = "ID") %>%
  left_join(sitecoords, by = "Site")

if (all(is.na(pca$Site))) {
  stop("No samples matched. Compare head(pca$ID) with head(meta$ID).")
}

# report and drop samples with no site or coordinates
missing <- pca %>% filter(is.na(lat_deg)) %>% count(Site)
if (nrow(missing) > 0) {
  message("Dropping samples with no site/coordinates:")
  print(missing)
}
pca <- pca %>% filter(!is.na(lat_deg))

# checks
nrow(pca)                    # number of samples plotted
sum(is.na(pca$Site))         # should be 0
sum(is.na(pca$lat_deg))      # should be 0

# order the sites from north to south (-lat_deg = highest latitude first)
pca <- pca %>% mutate(Site = fct_reorder(Site, -lat_deg))

pc1_lab <- paste0("PC1 (", round(pve$pve[1], 1), "%)")
pc2_lab <- paste0("PC2 (", round(pve$pve[2], 1), "%)")

##################################
# Shared aesthetics: fill = latitude (continuous), shape = site
##################################
n_sites <- nlevels(pca$Site)
site_shapes <- rep(c(21, 22, 23, 24, 25), length.out = n_sites)

lat_fill   <- scale_fill_viridis_c(option = "plasma", end = 0.9, name = "Latitude (°N)")
site_shape <- scale_shape_manual(values = site_shapes, name = "Site (north to south)")

legend_fix <- guides(
  shape = guide_legend(order = 1, override.aes = list(fill = "grey70", size = 4)),
  fill  = guide_colourbar(order = 2, barheight = 8)
)

##################################
# PCA plot
##################################
pca_plot <- ggplot(pca, aes(PC1, PC2, fill = lat_deg, shape = Site)) +
  geom_hline(yintercept = 0, linetype = "dashed", colour = "grey70") +
  geom_vline(xintercept = 0, linetype = "dashed", colour = "grey70") +
  geom_point(size = 3.5, alpha = 0.85, colour = "black", stroke = 0.4) +
  lat_fill + site_shape + legend_fix +
  labs(x = pc1_lab, y = pc2_lab) +
  theme_bw(base_size = 14) +
  theme(legend.key.height = unit(0.6, "cm"))
pca_plot

ggsave(pca_plot, file = paste0(OUTDIR, "/UrchinD_02_pca.png"),
       width = 9, height = 6.5, dpi = 300)

##################################
# PC score vs latitude
##################################
lat_plot <- pca %>%
  select(ID, Site, lat_deg, PC1, PC2) %>%
  pivot_longer(c(PC1, PC2), names_to = "PC", values_to = "score") %>%
  ggplot(aes(lat_deg, score, fill = lat_deg, shape = Site)) +
  geom_hline(yintercept = 0, linetype = "dashed", colour = "grey70") +
  geom_point(size = 3, alpha = 0.85, colour = "black", stroke = 0.4) +
  facet_wrap(~PC, ncol = 1, scales = "free_y") +
  lat_fill + site_shape + legend_fix +
  labs(x = "Latitude (°N)", y = "PC score") +
  theme_bw(base_size = 14) +
  theme(strip.background = element_rect(fill = "grey90"),
        strip.text = element_text(face = "bold")) +
  coord_flip()
lat_plot

ggsave(lat_plot, file = paste0(OUTDIR, "/UrchinD_02_pca_latitude.png"),
       width = 9, height = 7, dpi = 300)

##################################
# Map + PCA
##################################
world <- map_data("world")
sites <- pca %>% distinct(Site, lat_deg, lon_deg)

map_plot <- ggplot() +
  geom_polygon(data = world, aes(long, lat, group = group),
               fill = "grey90", colour = "grey60") +
  geom_point(data = sites, aes(lon_deg, lat_deg, fill = lat_deg, shape = Site),
             size = 5, colour = "black", stroke = 0.6) +
  lat_fill + site_shape +
  guides(shape = "none", fill = "none") +   # <- replaces legend_fix here
  coord_quickmap(xlim = range(sites$lon_deg) + c(-2, 2),
                 ylim = range(sites$lat_deg) + c(-2, 2)) +
  labs(x = "Longitude", y = "Latitude") +
  theme_bw(base_size = 14)

map_pca <- (map_plot + pca_plot) +
  plot_layout(widths = c(1, 1.2)) +   
  plot_annotation(tag_levels = "A")
map_pca

ggsave(map_pca, file = paste0(OUTDIR, "/UrchinD_02_pca_map.png"),
       width = 14, height = 6.5, dpi = 300)

