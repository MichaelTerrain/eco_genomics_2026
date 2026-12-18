library(tidyverse)
library(patchwork) 
setwd("~/Projects/eco_genomics_2026/population_genomics/Group_Proj") 

OUTDIR <- "~/Projects/eco_genomics_2026/population_genomics/Group_Proj/PCAout"

##################################
# Lg_LiD_02: read PCA
##################################
pca <- read_table("Lg_LiD_02.eigenvec", col_names = FALSE)
eigenval <- scan("Lg_LiD_02.eigenval")

pca <- pca[, -2]
names(pca)[1] <- "ID"
names(pca)[2:ncol(pca)] <- paste0("PC", 1:(ncol(pca) - 1))
head(pca)

# percentage variance explained
pve <- data.frame(PC = seq_along(eigenval),
                  pve = eigenval / sum(eigenval) * 100)

pve_plot <- ggplot(pve, aes(PC, pve)) +
  geom_col(fill = "grey30") +
  scale_x_continuous(breaks = pve$PC) +
  labs(x = "Principal component", y = "Percentage variance explained") +
  theme_bw(base_size = 14)
pve_plot

ggsave(pve_plot, file = paste0(OUTDIR, "/Lid_variance_02.png"),
       width = 6, height = 4, dpi = 300)

##################################
# Metadata
##################################
meta <- read_csv("~/Projects/eco_genomics_2026/population_genomics/mydata/sample_metadata.csv")
pca <- left_join(pca, meta, by = "ID")

# check every individual matched a row in the metadata: this should print 0
sum(is.na(pca$Site))


pca <- pca %>% mutate(Site = fct_reorder(Site, -Latitude))

# axis labels with the % variance explained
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
  shape = guide_legend(order = 1, ncol = 2,
                       override.aes = list(fill = "grey70", size = 3)),
  fill  = guide_colourbar(order = 2, barheight = 6)
)


legend_theme <- theme(legend.key.height = unit(0.4, "cm"),
                      legend.text  = element_text(size = 10),
                      legend.title = element_text(size = 11))

##################################
# PCA plot
##################################
pca_plot <- ggplot(pca, aes(PC1, PC2, fill = Latitude, shape = Site)) +
  geom_hline(yintercept = 0, linetype = "dashed", colour = "grey70") +
  geom_vline(xintercept = 0, linetype = "dashed", colour = "grey70") +
  geom_point(size = 3.5, alpha = 0.85, colour = "black", stroke = 0.4) +
  lat_fill + site_shape + legend_fix +
  labs(x = pc1_lab, y = pc2_lab) +
  theme_bw(base_size = 14) +
  legend_theme
pca_plot

ggsave(pca_plot, file = paste0(OUTDIR, "/LiD_2_pca.png"),
       width = 11, height = 7, dpi = 300)

##################################
# PC score vs latitude
##################################
lat_plot <- pca %>%
  select(ID, Site, Latitude, PC1, PC2) %>%
  pivot_longer(c(PC1, PC2), names_to = "PC", values_to = "score") %>%
  ggplot(aes(Latitude, score, fill = Latitude, shape = Site)) +
  geom_hline(yintercept = 0, linetype = "dashed", colour = "grey70") +
  geom_point(size = 3, alpha = 0.85, colour = "black", stroke = 0.4) +
  facet_wrap(~PC, ncol = 1, scales = "free_y") +
  lat_fill + site_shape + legend_fix +
  labs(x = "Latitude (°N)", y = "PC score") +
  theme_bw(base_size = 14) +
  theme(strip.background = element_rect(fill = "grey90"),
        strip.text = element_text(face = "bold")) +
  legend_theme +
  coord_flip()
lat_plot

ggsave(lat_plot, file = paste0(OUTDIR, "/Lg_02_pca_latitude.png"),
       width = 11, height = 8, dpi = 300)

##################################
# Map + PCA
##################################
world <- map_data("world")
sites <- pca %>% distinct(Site, Latitude, Longitude)


map_plot <- ggplot() +
  geom_polygon(data = world, aes(long, lat, group = group),
               fill = "grey90", colour = "grey60") +
  geom_point(data = sites, aes(Longitude, Latitude, fill = Latitude, shape = Site),
             size = 5, colour = "black", stroke = 0.6) +
  lat_fill + site_shape +
  guides(shape = "none", fill = "none") +
  # zoom to our sites, with a 2-degree margin all round
  coord_quickmap(xlim = range(sites$Longitude) + c(-2, 2),
                 ylim = range(sites$Latitude) + c(-2, 2)) +
  labs(x = "Longitude", y = "Latitude") +
  theme_bw(base_size = 14)

map_pca <- (map_plot + pca_plot) +
  plot_layout(widths = c(1, 1.2)) +
  plot_annotation(tag_levels = "A")
map_pca

ggsave(map_pca, file = paste0(OUTDIR, "/Lg_02_pca_map.png"),
       width = 16, height = 8, dpi = 300)

