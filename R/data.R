normalize_targeting_tf <- function(tf) {
    tf_chr <- as.character(tf)
    if (tf_chr %in% c("7", "LAST_7_DAYS", "last_7_days")) {
        return("7")
    }
    if (tf_chr %in% c("30", "LAST_30_DAYS", "last_30_days")) {
        return("30")
    }
    if (tf_chr %in% c("90", "LAST_90_DAYS", "last_90_days")) {
        return("90")
    }
    tf_chr
}

targeting_db_urls <- function(the_cntry, tf, ds) {
    tf_norm <- normalize_targeting_tf(tf)
    base_tag <- paste0(the_cntry, "-last_", tf_norm, "_days")
    ds_chr <- as.character(ds)
    ds_date <- suppressWarnings(as.Date(ds_chr))
    legacy_url <- paste0(
        "https://github.com/favstats/meta_ad_targeting/releases/download/",
        base_tag, "/", ds_chr, ".parquet"
    )
    if (!is.na(ds_date) && ds_date >= as.Date("2026-01-01")) {
        yr <- substr(ds_chr, 1, 4)
        shard_url <- paste0(
            "https://github.com/favstats/meta_ad_targeting/releases/download/",
            base_tag, "-", yr, "/", ds_chr, ".parquet"
        )
        return(c(shard_url, legacy_url))
    }
    legacy_url
}

normalize_report_tf_string <- function(timeframe) {
    if (is.numeric(timeframe)) {
        return(paste0("-last_", timeframe, "_days"))
    }
    tf_chr <- as.character(timeframe)
    if (tf_chr %in% c("7", "30", "90")) {
        return(paste0("-last_", tf_chr, "_days"))
    }
    if (tf_chr %in% c("last_7_days", "last_30_days", "last_90_days", "yesterday", "lifelong")) {
        return(paste0("-", tf_chr))
    }
    stop("Invalid `timeframe` value. Must be numeric (e.g., 7, 30, 90) or 'yesterday' / 'lifelong'.")
}

report_db_urls <- function(the_cntry, timeframe, ds) {
    tf_string <- normalize_report_tf_string(timeframe)
    ds_chr <- as.character(ds)
    ds_date <- suppressWarnings(as.Date(ds_chr))
    if (is.na(ds_date)) {
        stop("Invalid `ds` date: ", ds_chr)
    }
    file_name <- paste0(ds_chr, ".rds")
    base_tag <- paste0(the_cntry, tf_string)
    v2_legacy <- paste0("https://github.com/favstats/meta_ad_reports2/releases/download/", base_tag, "/", file_name)
    v1_legacy <- paste0("https://github.com/favstats/meta_ad_reports/releases/download/", base_tag, "/", file_name)

    if (ds_date <= as.Date("2025-07-05")) {
        return(c(v1_legacy, v2_legacy))
    }
    if (ds_date >= as.Date("2026-01-01")) {
        yr <- substr(ds_chr, 1, 4)
        v2_shard <- paste0(
            "https://github.com/favstats/meta_ad_reports2/releases/download/",
            base_tag, "-", yr, "/", file_name
        )
        return(c(v2_shard, v2_legacy))
    }
    v2_legacy
}

parse_targeting_metadata_html <- function(html_content, country_code, timeframe_suffix) {
    base_tag <- paste0(country_code, timeframe_suffix)
    parse_release_assets(html_content) %>%
        dplyr::filter(!is.na(filename), grepl("^\\d{4}-\\d{2}-\\d{2}\\.(rds|zip|parquet)$", filename)) %>%
        dplyr::mutate(release = base_tag) %>%
        dplyr::mutate_all(as.character) %>%
        dplyr::rename(tag = release, file_name = filename) %>%
        dplyr::arrange(desc(tag)) %>%
        tidyr::separate(tag, into = c("cntry", "tframe"), sep = "-", remove = FALSE) %>%
        dplyr::mutate(ds = stringr::str_remove(file_name, "\\.rds|\\.zip|\\.parquet")) %>%
        dplyr::distinct(cntry, ds, tframe) %>%
        tidyr::drop_na(ds) %>%
        dplyr::arrange(desc(ds))
}

#' Retrieve Targeting Data from GitHub Repository
#'
#' This function retrieves targeting data for a specific country and timeframe
#' from a GitHub repository hosting parquet files. The function uses the `arrow`
#' package to read the parquet file directly from the specified URL.
#' Note that the retreival of archived data is only possible three days after
#' a specified date.
#'
#' @param the_cntry Character. The ISO country code (e.g., "DE", "US").
#' @param tf Numeric or character. The timeframe in days ("yesterday", "7", "30", "90", "lifelong"). Note, some data points for lifelong in the past may be missing for some countries.
#' @param ds Character. A timestamp or identifier used to construct the file path (e.g., "2024-12-25").
#' @return A data frame containing the targeting data from the parquet file.
#' @importFrom arrow read_parquet
#' @export
#'
#' @examples
#' # Example usage
#' latest_data <- get_targeting_db(
#'   the_cntry = "DE",
#'   tf = 30,
#'   ds = "2024-10-25"
#' )
#' print(head(latest_data))
get_targeting_db <- function(the_cntry, tf, ds, remove_nas = T, verbose = F) {
    # Validate inputs
    if (missing(the_cntry) || missing(tf) || missing(ds)) {
        stop("All parameters (`the_cntry`, `tf`, `ds`) are required.")
    }

    urls <- targeting_db_urls(the_cntry, tf, ds)
    last_err <- NULL
    data <- NULL

    for (url in urls) {
        if (verbose) {
            message("Constructed URL: ", url)
        }
        res <- tryCatch({
            arrow::read_parquet(url)
        }, error = function(e) {
            last_err <<- e
            NULL
        })
        if (!is.null(res)) {
            data <- res
            break
        }
    }

    if (is.null(data)) {
        stop("Failed to retrieve or parse the parquet file. Error: ", if (!is.null(last_err)) last_err$message else "Not found")
    }

    if (verbose) {
        message("Data successfully retrieved.")
    }
    if (remove_nas) {
        if ("no_data" %in% names(data)) {
            data <- data %>% dplyr::filter(is.na(no_data))
            if (verbose) {
                message("Missing data successfully removed.")
            }
        }
    }
    return(data)
}

#' Retrieve Report Data from GitHub Repository
#'
#' This function retrieves a report for a specific country and timeframe
#' from a GitHub repository hosting RDS files. The file is downloaded
#' to a temporary location, read into R, and then deleted.
#'
#' @param the_cntry Character. The ISO country code (e.g., "DE", "US").
#' @param timeframe Character or Numeric. Timeframe in days (e.g., "30", "90") or "yesterday" / "lifelong".
#' @param ds Character. A timestamp or identifier used to construct the file name (e.g., "2024-12-25").
#' @param verbose Logical. Whether to print messages about the process. Default is `FALSE`.
#' @return A data frame or object read from the RDS file.
#' @export
#'
#' @examples
#' # Example usage
#' report_data <- get_report_db(
#'   the_cntry = "DE",
#'   timeframe = 30,
#'   ds = "2024-12-25",
#'   verbose = TRUE
#' )
#' print(head(report_data))
get_report_db <- function(the_cntry, timeframe, ds, verbose = FALSE) {
    # Validate inputs
    if (missing(the_cntry) || missing(timeframe) || missing(ds)) {
        stop("All parameters (`the_cntry`, `timeframe`, `ds`) are required.")
    }

    urls <- report_db_urls(the_cntry, timeframe, ds)
    temp_file <- tempfile(fileext = ".rds")
    on.exit({
        if (file.exists(temp_file)) {
            file.remove(temp_file)
            if (verbose) {
                message("Temporary file deleted.")
            }
        }
    }, add = TRUE)

    last_err <- NULL
    for (url in urls) {
        if (verbose) {
            message("Constructed URL: ", url)
            message("Downloading to temporary file: ", temp_file)
        }
        data <- tryCatch({
            download.file(url, destfile = temp_file, mode = "wb", quiet = !verbose)
            if (verbose) {
                message("File successfully downloaded.")
            }
            parsed <- readRDS(temp_file)
            if (verbose) {
                message("Data successfully read from the RDS file.")
            }
            parsed
        }, error = function(e) {
            last_err <<- e
            NULL
        })
        if (!is.null(data)) {
            return(data)
        }
    }

    stop("Failed to retrieve or parse the RDS file. Error: ", if (!is.null(last_err)) last_err$message else "Not found")
}

#' Retrieve Metadata for Targeting Data
#'
#' This function retrieves metadata for targeting data releases for a specific
#' country and timeframe from a GitHub repository.
#'
#' @param country_code Character. The ISO country code (e.g., "DE", "US").
#' @param timeframe Character. The timeframe to filter (e.g., "7", "30", or "90").
#' @param base_url Character. The base URL for the GitHub repository. Defaults to
#' `"https://github.com/favstats/meta_ad_targeting/releases/expanded_assets/"`.
#' @return A data frame containing metadata about available targeting data,
#' including file names, sizes, timestamps, and tags.
#' @importFrom httr GET content
#' @importFrom rvest html_elements html_text
#' @importFrom dplyr transmute mutate filter rename arrange
#' @importFrom tidyr separate
#' @importFrom tibble tibble
#' @export
#'
#' @examples
#' # Retrieve metadata for Germany for the last 30 days
#' metadata <- get_targeting_metadata("DE", "30")
#' print(metadata)
get_targeting_metadata <- function(country_code,
                                   timeframe,
                                   base_url = "https://github.com/favstats/meta_ad_targeting/releases/expanded_assets/") {
    # Validate inputs
    if (missing(country_code)) {
        stop("Parameter `country_code` is required.")
    }

    timeframe <- normalize_targeting_tf(timeframe)
    timeframe_suffix <- paste0("-last_", timeframe, "_days")
    base_tag <- paste0(country_code, timeframe_suffix)
    current_year <- max(2026L, as.integer(format(Sys.Date(), "%Y")))
    shard_tags <- paste0(base_tag, "-", rev(seq(2026L, current_year)))
    candidate_tags <- c(shard_tags, base_tag)
    base_prefix <- paste0(sub("/+$", "", base_url), "/")

    any_200 <- FALSE
    last_status <- NA_integer_
    metadata_list <- list()

    for (tag in candidate_tags) {
        url <- paste0(base_prefix, tag)
        response <- httr::GET(url)
        status <- httr::status_code(response)
        if (status == 200) {
            any_200 <- TRUE
            html_content <- xml2::read_html(httr::content(response, as = "text", encoding = "UTF-8"))
            parsed <- parse_targeting_metadata_html(html_content, country_code, timeframe_suffix)
            if (nrow(parsed) > 0) {
                metadata_list[[length(metadata_list) + 1L]] <- parsed
            }
        } else {
            last_status <- status
        }
    }

    if (!any_200) {
        stop("Failed to retrieve metadata from: ", paste0(base_prefix, base_tag), ". Status code: ", last_status)
    }

    if (length(metadata_list) == 0) {
        return(tibble::tibble(cntry = character(), ds = character(), tframe = character()))
    }

    dplyr::bind_rows(metadata_list) %>%
        dplyr::distinct(cntry, ds, tframe) %>%
        dplyr::arrange(desc(ds))
}
