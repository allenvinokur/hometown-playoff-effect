# app.R
# -----------------------------------------------------------------------------
# Hometown Playoff Effect: do local stocks move after the home team wins or
# loses a playoff game?
#
# Layout of this file:
#   1. Load packages, functions (R/) and precomputed data (data/)
#   2. UI   : sidebar with filters + Results / Game list / About tabs
#   3. Server: filter events -> add up abnormal returns -> stats -> charts
# All the math lives in R/event_study.R (unit tested). This file is just the
# interface around it.
# -----------------------------------------------------------------------------

library(shiny)
library(bslib)
library(plotly)
library(DT)
library(shinycssloaders)
library(markdown)   # needed by includeMarkdown() for the About tab

for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

# ---- 1. Data (made by the scripts in data-raw/) -----------------------------
events     <- readRDS("data/events.rds")
event_ar   <- readRDS("data/event_ar.rds")
metro_info <- readRDS("data/metro_info.rds")
is_demo    <- file.exists("data/DEMO_DATA")

all_metros <- sort(unique(events$metro))
season_rng <- range(events$season)

# Okabe-Ito colors: safe for color-blind viewers. We ALSO use different line
# styles and text labels, so meaning never depends on color alone.
col_win  <- "#0072B2"   # blue
col_loss <- "#D55E00"   # vermillion
result_colors <- c(Win = col_win, Loss = col_loss)

# Small helper: a label with an (i) icon that shows help text on hover.
lab <- function(text, tip) {
  tagList(text, " ", tooltip(tags$span("ⓘ", style = "cursor:help; color:#6c757d;"), tip))
}
pct <- function(x, d = 2) ifelse(is.na(x), "n/a", sprintf(paste0("%+.", d, "f%%"), 100 * x))

# ---- 2. UI -------------------------------------------------------------------
theme <- bs_theme(version = 5, bootswatch = "flatly",
                  base_font = font_collection("Segoe UI", "Roboto", "Helvetica Neue", "Arial", "sans-serif"),
                  primary = "#2C3E50")

sidebar_ui <- sidebar(
  width = 300,
  checkboxGroupInput("leagues", lab("Leagues", "Which leagues' playoff games to include."),
                     choices = c("NFL", "NBA", "MLB", "NHL"),
                     selected = c("NFL", "NBA", "MLB", "NHL"), inline = TRUE),
  radioButtons("game_type",
               lab("Which games", "Series-deciding = the game that ended a series (one team clinched, the other was eliminated). These are the highest-stakes games."),
               choices = c("All playoff games" = "all",
                           "Series-deciding games only" = "decider",
                           "Championship round only" = "final"),
               selected = "all"),
  sliderInput("window", lab("Event window (trading days)",
                            "Day 0 = first trading day after the game. 0 to 1 means we add up the abnormal return on day 0 and day +1."),
              min = -5, max = 10, value = c(0, 1), step = 1),
  sliderInput("seasons", "Seasons", min = season_rng[1], max = season_rng[2],
              value = season_rng, step = 1, sep = ""),
  selectizeInput("metros", lab("Cities", "Leave empty to use every city. Type to search."),
                 choices = all_metros, multiple = TRUE,
                 options = list(placeholder = "All cities")),
  accordion(
    open = FALSE,
    accordion_panel(
      "Advanced settings",
      radioButtons("size_group", lab("Which hometown stocks", "Small = below the median market cap of our sample that day (using the previous day's value). Past research finds sentiment effects are strongest in small stocks."),
                   choices = c("All", "Small", "Large"), selected = "All", inline = TRUE),
      radioButtons("weight", lab("Weighting", "Equal = every firm counts the same. Value = bigger firms count more (closer to what an index fund holds)."),
                   choices = c("Equal" = "ew", "Value" = "vw"), selected = "ew", inline = TRUE),
      radioButtons("model", lab("Normal-return model", "Market model = adjusts for each city's beta, estimated on days -250 to -30. Market-adjusted = simply city return minus market return."),
                   choices = c("Market model" = "ar_mm", "Market-adjusted" = "ar_ma"),
                   selected = "ar_mm"),
      sliderInput("min_firms", lab("Min. firms in city portfolio", "Cities with very few public companies give noisy results."),
                  min = 1, max = 50, value = 10),
      checkboxInput("drop_mixed", lab("Drop mixed-signal days", "Drop days when another team from the same city had the opposite result (e.g. one NY team won and another lost)."),
                    value = TRUE),
      sliderInput("cost_bps", lab("Your round-trip trading cost (bps)", "1 basis point = 0.01%. Used to judge whether a move is big enough to trade."),
                  min = 0, max = 50, value = 10, step = 1)
    )
  ),
  helpText("Returns are cumulative abnormal returns (CAR) in %, not annualized.")
)

results_tab <- nav_panel(
  "Results",
  if (is_demo) div(class = "alert alert-warning mb-2", strong("DEMO DATA: "),
                   "these numbers come from simulated stock returns with a planted -0.20% effect after losses. Run the data-raw scripts with WRDS to see real results."),
  uiOutput("headline"),
  layout_columns(
    col_widths = c(4, 4, 4), fill = FALSE,
    uiOutput("box_loss"), uiOutput("box_win"), uiOutput("box_diff")
  ),
  navset_card_tab(
    height = 430, full_screen = TRUE,
    nav_panel("Average path", withSpinner(plotlyOutput("path_plot", height = "420px"))),
    nav_panel("By city", withSpinner(plotlyOutput("city_plot", height = "420px"))),
    nav_panel("By league & game type", withSpinner(plotlyOutput("league_plot", height = "420px"))),
    nav_panel("Spread of outcomes", withSpinner(plotlyOutput("hist_plot", height = "420px")))
  )
)

games_tab <- nav_panel(
  "Game list",
  card(
    full_screen = TRUE, fill = FALSE,
    card_header(div(class = "d-flex justify-content-between align-items-center",
                    "Every game in your current filter, with its CAR",
                    downloadButton("download", "Download CSV", class = "btn-sm"))),
    DTOutput("event_table")
  )
)

about_tab <- nav_panel("About & method", card(includeMarkdown("about.md")))

ui <- page_navbar(
  title = "Hometown Playoff Effect",
  theme = theme,
  header = tags$style(HTML("
    .badge { font-size: 0.85rem; }
    .bslib-value-box .value-box-value { font-size: 1.9rem; }
    .bslib-value-box p { margin-bottom: 0.1rem; font-size: 0.9rem; }
    .bslib-value-box .value-box-area { padding: 0.6rem 1rem !important; }
  ")),
  sidebar = sidebar_ui,
  fillable = FALSE,
  results_tab, games_tab, about_tab
)

# ---- 3. Server ---------------------------------------------------------------
server <- function(input, output, session) {

  # (a) Which events match the filters? -----------------------------------
  filtered_events <- reactive({
    validate(need(length(input$leagues) > 0, "Pick at least one league."))
    e <- events[events$league %in% input$leagues &
                events$season >= input$seasons[1] & events$season <= input$seasons[2], ]
    if (input$game_type == "decider") e <- e[e$is_decider, ]
    if (input$game_type == "final")   e <- e[e$is_final_round, ]
    if (length(input$metros) > 0)     e <- e[e$metro %in% input$metros, ]
    if (isTRUE(input$drop_mixed))     e <- e[!e$mixed_signal, ]
    e
  })

  # (b) Abnormal returns for those events, for the chosen portfolio --------
  filtered_ar <- reactive({
    a <- event_ar[event_ar$size_group == input$size_group &
                  event_ar$weight == input$weight &
                  event_ar$event_id %in% filtered_events()$event_id &
                  event_ar$n_firms >= input$min_firms, ]
    a$result <- filtered_events()$result[match(a$event_id, filtered_events()$event_id)]
    a
  })

  # (c) One CAR per event over the chosen window ---------------------------
  cars <- reactive({
    a <- filtered_ar()
    car <- car_by_event(a, input$window[1], input$window[2], input$model)
    out <- merge(filtered_events(), car, by = "event_id")
    validate(need(nrow(out) > 0,
                  "No games match these filters. Try adding leagues, cities or seasons."))
    out
  })

  # (d) Statistics (bootstrap can take ~0.5 s, so cache by inputs) ---------
  stats <- reactive({
    d <- cars()
    lose <- d[d$result == "Loss", ]; win <- d[d$result == "Win", ]
    list(loss = summarize_car(lose$car, lose$day0),
         win  = summarize_car(win$car, win$day0),
         diff = compare_car(win$car, lose$car))
  }) |> bindCache(input$leagues, input$game_type, input$window, input$seasons,
                  input$metros, input$drop_mixed, input$size_group,
                  input$weight, input$model, input$min_firms)

  window_text <- reactive(sprintf("days %+d to %+d", input$window[1], input$window[2]))

  # ---- Headline: lead with the answer ------------------------------------
  output$headline <- renderUI({
    s <- stats()
    call_l <- signal_call(s$loss, input$cost_bps)
    call_w <- signal_call(s$win, input$cost_bps)
    badge <- function(call) {
      bg <- switch(call$level, signal = "#1b7837", weak = "#F0C808", "#6c757d")
      fg <- if (call$level == "weak") "#000000" else "#ffffff"
      span(class = "badge", style = sprintf("background:%s; color:%s;", bg, fg), call$label)
    }
    card(
      class = "mb-2",
      card_body(padding = c("0.75rem", "1rem"),
        h5(class = "mb-2", "Should you trade hometown stocks after a playoff game?"),
        p(class = "mb-1", strong("After a loss: "), badge(call_l), " ", call_l$detail),
        p(class = "mb-0", strong("After a win: "), badge(call_w), " ", call_w$detail)
      )
    )
  })

  box <- function(title, s, color) {
    value_box(
      title = title,
      value = pct(s$mean),
      p(sprintf("95%% range: %s to %s", pct(s$ci_low), pct(s$ci_high))),
      p(sprintf("%s games · t = %.2f", format(s$n, big.mark = ","), s$t)),
      theme = value_box_theme(bg = "#ffffff", fg = color),
      class = "border", height = "135px"
    )
  }
  # req() quietly blanks these boxes when no league is picked (the headline
  # area already shows the "Pick at least one league" message).
  output$box_loss <- renderUI({ req(length(input$leagues) > 0)
    box(paste("CAR after a LOSS,", window_text()), stats()$loss, col_loss) })
  output$box_win  <- renderUI({ req(length(input$leagues) > 0)
    box(paste("CAR after a WIN,", window_text()), stats()$win, col_win) })
  output$box_diff <- renderUI({
    req(length(input$leagues) > 0)
    d <- stats()$diff
    value_box(
      title = "Win minus loss spread",
      value = pct(d$diff),
      p(sprintf("p-value = %s (Welch t-test)", ifelse(is.na(d$p), "n/a", format.pval(d$p, digits = 2)))),
      p("A long-winners / short-losers bet earns this before costs."),
      theme = value_box_theme(bg = "#ffffff", fg = "#2C3E50"), class = "border", height = "135px"
    )
  })

  # ---- Charts --------------------------------------------------------------
  output$path_plot <- renderPlotly({
    # Always show the full -5..+10 day path so the user can see what happened
    # BEFORE the game too (a pre-game drift would be a warning sign). The
    # window they picked is shaded.
    a <- filtered_ar()
    a <- a[a$event_id %in% cars()$event_id, ]
    p <- caar_path(a, -5, 10, input$model, "result")
    validate(need(!is.null(p), "Not enough data for this chart."))
    fig <- plot_ly()
    for (g in c("Loss", "Win")) {
      d <- p[p$group == g, ]
      if (nrow(d) == 0) next
      fig <- fig |>
        add_ribbons(data = d, x = ~day, ymin = ~lo * 100, ymax = ~hi * 100,
                    fillcolor = paste0(result_colors[[g]], "33"), line = list(width = 0),
                    name = paste(g, "95% band"), hoverinfo = "skip") |>
        add_lines(data = d, x = ~day, y = ~caar * 100, name = paste("After a", tolower(g)),
                  line = list(color = result_colors[[g]], width = 3,
                              dash = if (g == "Loss") "dash" else "solid"),
                  text = ~sprintf("%s, day %+d<br>Avg. cumulative AR: %.3f%%<br>%d games",
                                  g, day, caar * 100, n),
                  hoverinfo = "text")
    }
    fig |> layout(
      title = list(text = "Average cumulative abnormal return from day -5 (shaded = your window)",
                   font = list(size = 14)),
      xaxis = list(title = "Trading days relative to the game (0 = first trading day after)", dtick = 1),
      yaxis = list(title = "Avg. cumulative abnormal return (%)", zeroline = TRUE),
      shapes = list(list(type = "rect", xref = "x", yref = "paper",
                         x0 = input$window[1] - 0.5, x1 = input$window[2] + 0.5, y0 = 0, y1 = 1,
                         fillcolor = "#999999", opacity = 0.15, line = list(width = 0)),
                    list(type = "line", xref = "x", yref = "paper", x0 = -0.5, x1 = -0.5,
                         y0 = 0, y1 = 1, line = list(dash = "dot", color = "#555555"))),
      legend = list(orientation = "h", y = -0.25))
  })

  output$city_plot <- renderPlotly({
    d <- cars()
    agg <- aggregate(car ~ metro + result, d, function(x) c(m = mean(x), n = length(x)))
    agg <- data.frame(metro = agg$metro, result = agg$result,
                      m = agg$car[, "m"], n = agg$car[, "n"])
    agg <- agg[agg$n >= 5, ]   # hide tiny groups (too noisy)
    validate(need(nrow(agg) > 0, "Need at least 5 games per city to show this chart."))
    # Show the 15 cities with the most games so the chart stays readable
    ord <- names(sort(tapply(agg$n, agg$metro, sum)))
    ord <- utils::tail(ord, 15)
    agg <- agg[agg$metro %in% ord, ]
    agg$metro <- factor(agg$metro, levels = ord)
    plot_ly(agg, y = ~metro, x = ~m * 100, color = ~result, colors = result_colors,
            type = "bar", orientation = "h",
            text = ~sprintf("%s after a %s<br>Avg. CAR %.3f%%<br>%d games", metro, tolower(result), m * 100, n),
            hoverinfo = "text", textposition = "none") |>
      layout(title = list(text = "Average CAR by city (15 cities with the most games)", font = list(size = 14)),
             xaxis = list(title = "Avg. CAR (%)"), yaxis = list(title = ""),
             barmode = "group", legend = list(orientation = "h", y = -0.2))
  })

  output$league_plot <- renderPlotly({
    d <- cars()
    agg <- aggregate(car ~ league + outcome, d, function(x) c(m = mean(x), se = sd(x) / sqrt(length(x)), n = length(x)))
    agg <- data.frame(league = agg$league, outcome = agg$outcome,
                      m = agg$car[, "m"], se = agg$car[, "se"], n = agg$car[, "n"])
    agg$outcome <- factor(agg$outcome, c("Eliminated", "Loss", "Win", "Clinched series"))
    plot_ly(agg, x = ~league, y = ~m * 100, color = ~outcome,
            colors = c("#D55E00", "#E69F00", "#56B4E9", "#0072B2"), type = "bar",
            error_y = ~list(array = 1.96 * se * 100, color = "#333333"),
            text = ~sprintf("%s, %s<br>Avg. CAR %.3f%% (±%.3f)<br>%d games", league, outcome, m * 100, 1.96 * se * 100, n),
            hoverinfo = "text", textposition = "none") |>
      layout(title = list(text = "Average CAR by league and game result (bars = 95% range)", font = list(size = 14)),
             xaxis = list(title = ""), yaxis = list(title = "Avg. CAR (%)"),
             barmode = "group", legend = list(orientation = "h", y = -0.2))
  })

  output$hist_plot <- renderPlotly({
    d <- cars()
    plot_ly(alpha = 0.55) |>
      add_histogram(data = d[d$result == "Loss", ], x = ~car * 100, name = "After a loss",
                    marker = list(color = col_loss, pattern = list(shape = "/"))) |>
      add_histogram(data = d[d$result == "Win", ], x = ~car * 100, name = "After a win",
                    marker = list(color = col_win)) |>
      layout(barmode = "overlay",
             title = list(text = "How spread out are the individual game CARs?", font = list(size = 14)),
             xaxis = list(title = paste0("CAR, ", window_text(), " (%)")),
             yaxis = list(title = "Number of games"), legend = list(orientation = "h", y = -0.2))
  })

  # ---- Game list + download ------------------------------------------------
  table_data <- reactive({
    d <- cars()
    d <- d[order(d$game_date, decreasing = TRUE),
           c("game_date", "league", "team_name", "opponent_name", "outcome", "metro", "day0", "car")]
    d$car <- round(d$car * 100, 3)
    names(d) <- c("Game date", "League", "Team", "Opponent", "Result", "City",
                  "Day 0 (trading)", "CAR (%)")
    d
  })
  output$event_table <- renderDT(datatable(table_data(), rownames = FALSE, filter = "top",
                                           options = list(pageLength = 15, scrollX = TRUE)))
  output$download <- downloadHandler(
    filename = function() paste0("hometown_playoff_cars_", Sys.Date(), ".csv"),
    content = function(file) write.csv(table_data(), file, row.names = FALSE)
  )
}

shinyApp(ui, server)
