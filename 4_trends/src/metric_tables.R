# Make two latex tables for paper

# Housekeeping ------------------------------------------------------------

pacman::p_load(
  dplyr,
  stringr,
  knitr,
  kableExtra,
  RefManageR,
  fuzzyjoin,
  tidyr,
  purrr,
  here
)

pacman::p_load_gh("ChrisDonovan307/projecter")


# Body Table --------------------------------------------------------------

# Pulling from giant table, here we pull out relevant columns for the table that
# goes into the body of the paper and make a latex table. We are also putting in
# a placeholder column for our trend graphs.

giant_tab <- readRDS(here::here("0_prep", "output", "dp_meta.rds"))
get_str(giant_tab)

## Ref Manager -------------------------------------------------------------

# Pull from bibtex file to convert shorthand citations into cite keys
# bib_file <- ReadBib(here::here("assets", "SM_Data_Survey.bib"))
bib_file <- ReadBib(here::here("assets", "sm_data_survey_full.bib"))
bib <- imap(
  bib_file,
  ~ {
    if (length(.x$author) > 2) {
      label <- paste0(.x$author$family[[1]], " et al. (", .x$year, ")")
    } else if (length(.x$author) == 2) {
      label <- paste0(
        .x$author$family[[1]],
        " \\& ",
        .x$author$family[[2]],
        " (",
        .x$year,
        ")"
      )
    } else if (length(.x$author) == 1) {
      label <- paste0(.x$author$family[[1]], " (", .x$year, ")")
    } else {
      return(NULL)
    }
    data.frame(
      key = .y,
      label = label,
      # Strip to alphanumerics
      title = str_replace_all(tolower(.x$title %||% ""), "[^a-z0-9]", "")
    )
  }
) %>%
  dplyr::bind_rows()

# Collapse duplicate bib entries
bib <- bib %>%
  dplyr::arrange(key) %>%
  dplyr::group_by(label, title) %>%
  dplyr::slice(1) %>%
  dplyr::ungroup() %>%
  dplyr::select(key, label)
get_str(bib)


## Citation Matching -------------------------------------------------------

# Match citations column with key from bib files
get_str(bib)
get_str(giant_tab)

# Split citations on commas
giant_tab <- giant_tab %>%
  mutate(
    citations = str_split(shorthand_citations, ","),
    row_id = row_number() # Use this to group by later
  ) %>%
  tidyr::unnest(citations) %>%
  mutate(citations = str_trim(citations))
get_str(giant_tab)

# Join long table to bib labels and keys
norm_cite <- function(x) str_squish(str_replace_all(x, "\\\\&", "&"))

giant_tab <- giant_tab %>%
  mutate(citations = norm_cite(citations)) %>%
  left_join(
    bib %>% mutate(label = norm_cite(label)),
    by = c("citations" = "label"),
    relationship = "many-to-many"
  )
get_str(giant_tab)

giant_tab %>%
  select(citations, key) %>%
  print(n = 1000)
# Check for accuracy here

# Remove NA rows
giant_tab <- giant_tab %>%
  filter(citations != "NA", citations != "", !is.na(key))

# Collapse back down, make list cols for keys. distinct() so a row can't use same label twice
keys <- giant_tab %>%
  distinct(row_id, key) %>%
  group_by(row_id) %>%
  summarize(citations = paste0(key, collapse = ","))
get_str(keys)

# Format citations
keys <- keys %>%
  mutate(
    citations = case_when(
      is.na(citations) | citations == "NA" ~ "\\textemdash",
      !is.na(citations) ~ paste0("\\cite{", citations, "}"),
      .default = NA
    )
  )
keys$citations %>% head()

# Join keys back to giant_tab. Collapse the unnested citation rows back down to
# one row per original row first, otherwise metrics with multiple citations get
# duplicated.
get_str(giant_tab)
get_str(keys)

giant_tab <- giant_tab %>%
  select(-citations, -key) %>%
  distinct(row_id, .keep_all = TRUE) %>%
  left_join(
    keys %>% rename(latex_citation = citations),
    by = "row_id"
  )
get_str(giant_tab)
# giant_tab %>%
#   filter(indicator == "Biodiversity") %>%
#   select(shorthand_citations, latex_citation)

## Wrangle table --------------------------------------------------

trend_files <- dir("4_trends/output/trend_plots")
trend_file_vars <- trend_files %>%
  str_remove_all("fig_trend_") %>%
  str_remove_all("\\.png")

get_str(giant_tab)
body_table <- giant_tab %>%
  select(
    dimension,
    indicator,
    metric,
    definition,
    units,
    mean,
    sd,
    scale = resolution,
    weighting,
    source,
    variable_name # use this to link to trend graph, then drop
  ) %>%
  mutate(
    # Paste together mean and sd into one col
    across(c(mean, sd), ~ round(.x, 2)),
    mean_sd = case_when(
      !is.na(mean) & !is.na(sd) ~ paste0(mean, " (", sd, ")"),
      .default = NA
    ),

    # Where we have a metric, include an image of trend
    trend = case_when(
      metric != "NONE" & variable_name %in% trend_file_vars ~
        paste0(
          "\\includegraphics[width=\\hsize,valign=c]{fig_trend_",
          variable_name,
          ".png}"
        ),
      .default = NA_character_
    ),

    # Make indicators italic
    indicator = paste0("\\textit{", indicator, "}"),

    # Manually escape (so that we don't excape in kbl())
    across(
      everything(),
      ~ .x %>%
        str_replace_all("%", " percent") %>%
        str_replace_all("\\$", " dollars")
    ),

    # Put a space between Tradition and Heritage
    indicator = case_when(
      str_detect(indicator, "Tradition") ~ "Tradition and Heritage",
      .default = indicator
    ),

    # Fix formatting of weighting
    weighting = weighting %>%
      str_to_title() %>%
      str_replace_all("none", "None") %>%
      str_replace_all("Gdp", "GDP") %>%
      str_replace_all("Of", "of"),
    scale = str_to_title(scale)
  ) %>%
  # Final order of columns
  select(
    dimension,
    indicator,
    metric,
    definition,
    mean_sd,
    units,
    scale,
    trend,
    weighting,
    source
  ) %>%
  # Format headers
  setNames(c(names(.) %>% snakecase::to_title_case())) %>%
  rename("Metric Definition" = "Definition") %>%
  rename("$\\mu (\\sigma)$" = "Mean Sd") %>%
  # Missing cells should all be \textemdash
  mutate(across(
    everything(),
    ~ case_when(
      .x %in% c("NONE", "None", "none") | is.na(.x) ~ "\\textemdash",
      .default = .x
    )
  ))

dims <- body_table[[1]]
body_table <- select(body_table, -1)
inds <- body_table$Indicator
n_col <- ncol(body_table)

get_str(body_table)
body_table$Trend

# Get baseline table
body_latex <- body_table %>%
  kbl(
    format = "latex",
    caption = "Metric Attributes and Trends",
    escape = FALSE
  ) %>%
  kable_styling(
    font_size = 10
  )
body_latex

# Remove existing table formatting
body <- body_latex %>%
  str_split_i("\\\\begin\\{tabular\\}\\[t\\]\\{[^}]+\\}\\n", 2) %>%
  str_replace("^\\\\begin\\{tabular\\}\\[t\\]\\{[^}]+\\}\\s*", "") %>%
  str_remove_all("\\\\hline\n") %>%
  str_remove("\\\\end\\{tabular\\}\n\\\\end\\{table\\}")
body %>%
  cat()

body_lines <- str_split(body, "\n")[[1]] %>%
  keep(nzchar)
rows <- body_lines[-1]
stopifnot(length(rows) == length(dims))

# Indicator runs (within a dimension) get merged. 
# \\* prevents a page break inside run
group <- paste(dims, inds)
same_next <- group == lead(group, default = "")
rows <- if_else(same_next, str_replace(rows, "\\\\\\\\$", "\\\\\\\\*"), rows)

# Label row before each dimension, kept on the same page as its first metric
new_dim <- dims != lag(dims, default = "")
label_rows <- paste0(
  "\\SetCell[c=", n_col, "]{l}\\textbf{", dims, "}",
  strrep(" &", n_col - 1), " \\\\*"
)
rows <- if_else(new_dim, paste0(label_rows, "\n", rows), rows)
body <- paste0(c(body_lines[1], rows, ""), collapse = "\n")

# Merge specs, in table row numbers (header is row 1)
tab_row <- 1 + seq_along(dims) + cumsum(new_dim)
runs <- rle(group)
run_start <- cumsum(c(1, head(runs$lengths, -1)))
merges <- paste0(
  "  cell{", tab_row[run_start], "}{1}={r=", runs$lengths, "}{l},\n"
)[runs$lengths > 1]
label_specs <- paste0(
  "  row{", tab_row[new_dim] - 1, "}={bg=gray!15},\n"
)

# Add our own header and footer
# indicator,
# metric,
# definition,
# mean_sd,
# units,
# trend,
# weighting,
# source
header_open <- "\\begin{landscape}
\\scriptsize
\\begin{longtblr}[
  % placement = htbp, % NOTE: cannot float
  caption = Metric Attributes and Data Sources,
  label = {tab:tab_metrics_body},
  remark{Note} = {
    Metrics were collected at the county level where possible,
    otherwise at the state level. These scales are represented accordingly by $\\mu$
    and $\\sigma$. Trend graphs show locally estimated regression lines in each metric
    from 2000-2024 in blue, with state or counties in grey.
    Metrics in units of USD were inflation adjusted to 2024 using the CPI.
    Metrics without a trend graph were available for only a
    single year. Weighting variables were used in regression analyses only.
    Smoothed weights were 5-year metrics from USDA NASS or US Census Bureau
    ACS-5 and interpolated linearly between data points.
  }
]{
"
header_close <- "  rowhead = 1,
  row{1} = {font=\\bfseries},
  colsep = 1pt, % Spaces between column lines and text/figure
  cells={halign=c,valign=m}, % Center horizontal and vertical
  column{1}={wd=2cm}, % indicator
  column{2}={wd=2cm}, % metric
  column{3}={wd=4cm}, % definition
  column{4}={wd=1.75cm}, % mean, sd
  column{5}={wd=1.5cm}, % units
  column{6}={wd=1.25cm}, % scale
  column{7}={wd=1.25cm}, % trend
  column{8}={wd=1.75cm}, % weighting
  column{9}={wd=3cm}, % source
  vlines,
  % hline{1,2,Z}={solid} % for only header and footer
  hlines, % all horizontal lines
}
"
header <- paste0(
  header_open,
  "  % Dimension label rows and indicator merges, generated from data\n",
  paste0(label_specs, collapse = ""),
  paste0(merges, collapse = ""),
  header_close
)

footer <- "\\end{longtblr}\n\\end{landscape}"

# Put them all together
body_out <- paste0(header, body, footer)
cat(body_out)

# Save this to latex file
writeLines(body_out, "4_trends/output/tab_metrics_body.tex")


# Appendix Table ----------------------------------------------------------

## Start Table -------------------------------------------------------------

#' To include:
#'  indicator
#'  metric
#'  n_counties
#'  n_years
#'  year_range
#'  resolution
#'  updates
#'  supporting literature

# All indicators, including those without metrics, so every citation appears
get_str(giant_tab)
app_table <- giant_tab %>%
  select(
    indicator,
    metric,
    updates,
    desirable,
    states = n_states,
    counties = n_counties,
    years = n_years,
    range = year_range,
    citations = latex_citation
  ) %>%
  mutate(
    desirable = case_when(
      str_detect(desirable, "lower") ~ "lower",
      str_detect(desirable, "higher") ~ "higher",
      str_detect(desirable, "target") ~ "target",
      .default = NA
    ),
    across(c(updates, desirable), ~ str_to_title(.x)),
    across(-citations, ~ str_replace_all(.x, "&", "\\\\&")),
  ) %>%
  setNames(c(str_to_title(names(.))))
get_str(app_table)
app_table
app_table$Desirable


## Fixes -------------------------------------------------------------------

# Consumer price index - turn NAs into dashes
app_table <- app_table %>%
  mutate(
    across(
      c(Desirable, States, Counties, Years, Range),
      ~ case_when(
        Metric == "Consumer Price Index for food at home" ~ "\\textemdash",
        .default = as.character(.x)
      )
    )
  )
app_table %>%
  filter(Metric == "Consumer Price Index for food at home")

# Missing cells should all be \textemdash
app_table <- app_table %>%
  mutate(across(
    everything(),
    ~ case_when(
      .x %in% c("NONE", "None", "none", "NA") | is.na(.x) ~ "\\textemdash",
      .default = as.character(.x)
    )
  ))
get_str(app_table)


## Latex -------------------------------------------------------------------

# Get baseline table
app_latex <- app_table %>%
  kbl(
    format = "latex",
    caption = "Supplemental Metric Data",
    escape = FALSE
  ) %>%
  kable_styling(
    font_size = 10
  )
app_latex

# Remove existing table formatting
app_body <- app_latex %>%
  str_split_i("\\\\begin\\{tabular\\}\\[t\\]\\{[^}]+\\}\\n", 2) %>%
  str_replace("^\\\\begin\\{tabular\\}\\[t\\]\\{[^}]+\\}\\s*", "") %>%
  str_remove_all("\\\\hline\n") %>%
  str_remove("\\\\end\\{tabular\\}\n\\\\end\\{table\\}")
cat(app_body)

app_header <- "\\begin{landscape}
\\scriptsize
\\begin{longtblr}[
  caption = Supplementary Metric Information,
  label = {tab:tab_metrics_appendix},
  remark{Note} = {Resolution reflects the finest scale to which data were
  calculated for analyses. Metrics derived from spatial datasets are available
  at finer scales. The Desirable column shows the direction of change that the
  authors considered beneficial. Metrics were excluded from trend analyses if
  the desirable state was a target. The States and Counties columns show the
  number of each that the metric is available for, out of a total of 9 states
  and 209 counties in the Northeast, not including Connecticut. Years describes
  the total number of years represented by each metric, and Range describes the
  difference between the first and last year available. Indicators without
  metrics are included to show their supporting literature.}
]{
  rowhead = 1,
  row{1} = {font=\\bfseries},
  colsep = 2pt, % Spaces between column lines and text/figure
  cells={halign=c,valign=m}, % Center horizontal and vertical
  column{1-3}={wd=2cm}, % indicator, metric, updates
  column{4}={wd=1.5cm}, % Desirable
  column{5-8}={wd=1.75cm}, % States, counties, years, range
  column{9}={wd=3.25cm}, % Citations
  vlines,
  % hline{1,2,Z}={solid} % for only header and footer
  hlines, % all horizontal lines
}
"

app_footer <- "\\end{longtblr}
\\end{landscape}"

# Put them all together
app_body_out <- paste0(app_header, app_body, app_footer)
cat(app_body_out)

# Save this to latex file
writeLines(app_body_out, "4_trends/output/tab_metrics_appendix.tex")
