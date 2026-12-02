test_that("targeting_db_urls prioritizes year-sharded tags from 2026 onward with legacy fallback", {
  expect_equal(
    targeting_db_urls("US", 7, "2025-12-31"),
    "https://github.com/favstats/meta_ad_targeting/releases/download/US-last_7_days/2025-12-31.parquet"
  )
  expect_equal(
    targeting_db_urls("US", "LAST_30_DAYS", "2026-11-30"),
    c(
      "https://github.com/favstats/meta_ad_targeting/releases/download/US-last_30_days-2026/2026-11-30.parquet",
      "https://github.com/favstats/meta_ad_targeting/releases/download/US-last_30_days/2026-11-30.parquet"
    )
  )
  expect_equal(
    targeting_db_urls("DE", 90, "2027-01-05"),
    c(
      "https://github.com/favstats/meta_ad_targeting/releases/download/DE-last_90_days-2027/2027-01-05.parquet",
      "https://github.com/favstats/meta_ad_targeting/releases/download/DE-last_90_days/2027-01-05.parquet"
    )
  )
})

test_that("report_db_urls handles legacy, late-2025, and year-sharded 2026+ releases", {
  expect_equal(
    report_db_urls("US", 90, "2025-07-05"),
    c(
      "https://github.com/favstats/meta_ad_reports/releases/download/US-last_90_days/2025-07-05.rds",
      "https://github.com/favstats/meta_ad_reports2/releases/download/US-last_90_days/2025-07-05.rds"
    )
  )
  expect_equal(
    report_db_urls("DE", "30", "2025-10-04"),
    "https://github.com/favstats/meta_ad_reports2/releases/download/DE-last_30_days/2025-10-04.rds"
  )
  expect_equal(
    report_db_urls("US", 90, "2026-11-29"),
    c(
      "https://github.com/favstats/meta_ad_reports2/releases/download/US-last_90_days-2026/2026-11-29.rds",
      "https://github.com/favstats/meta_ad_reports2/releases/download/US-last_90_days/2026-11-29.rds"
    )
  )
  expect_equal(
    report_db_urls("GB", "lifelong", "2027-02-01"),
    c(
      "https://github.com/favstats/meta_ad_reports2/releases/download/GB-lifelong-2027/2027-02-01.rds",
      "https://github.com/favstats/meta_ad_reports2/releases/download/GB-lifelong/2027-02-01.rds"
    )
  )
})

test_that("parse_targeting_metadata_html parses dates cleanly without separate warnings", {
  html_doc <- xml2::read_html(testthat::test_path("fixtures", "expanded_assets.html"))
  out <- expect_no_warning(parse_targeting_metadata_html(html_doc, "US", "-last_7_days"))
  expect_equal(nrow(out), 2)
  expect_equal(unique(out$cntry), "US")
  expect_equal(unique(out$tframe), "last_7_days")
  expect_equal(out$ds, c("2025-07-07", "2025-07-06"))
})

test_that("get_additional_page_info_db tries -additional-page_info before -page_info fallback", {
  skip_if_not_installed("arrow")
  seen_urls <- character()
  testthat::local_mocked_bindings(
    read_parquet = function(file, ...) {
      seen_urls <<- c(seen_urls, file)
      if (grepl("RO-additional-page_info\\.parquet$", file)) {
        stop("HTTP 404 Not Found")
      }
      tibble::tibble(page_id = "123", adArchiveID = "999")
    },
    .package = "arrow"
  )

  res <- get_additional_page_info_db("RO", verbose = FALSE)
  expect_equal(
    seen_urls,
    c(
      "https://github.com/favstats/meta_ad_targeting/releases/download/AdditionalPageInfo/RO-additional-page_info.parquet",
      "https://github.com/favstats/meta_ad_targeting/releases/download/AdditionalPageInfo/RO-page_info.parquet"
    )
  )
  expect_equal(res$country_code, "RO")
  expect_equal(res$page_id, "123")
})
