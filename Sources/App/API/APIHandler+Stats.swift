import Fluent
import Foundation
import Vapor
import WatchSwiftyAPI

extension APIHandler {
    /// Handles `GET /api/v1/stats`: the user's statistics from `StatsService` (periods, charts, services, top lists,
    /// genres, years, ratings).
    /// - Parameter input: The generated operation input (optional query `year`).
    /// - Returns: `.ok` with the statistics.
    /// - Throws: `APIError.unauthorized` / `APIError.tokenExpired` without a valid bearer token, database errors.
    func getStats(_ input: Operations.getStats.Input) async throws -> Operations.getStats.Output {
        let user = try APIContext.requireUser()
        let request = try APIContext.request()
        let stats = try await StatsService(db: request.db, today: request.watches.today())
            .stats(userID: user.requireID(), year: input.query.year)
        /// Maps a movie statistic to the API schema.
        func movie(_ m: MovieStat) -> Components.Schemas.MovieStat {
            .init(tmdbId: m.tmdbID, name: m.name, posterPath: m.posterPath, watches: m.watches, minutes: m.minutes, rating: m.rating)
        }
        /// Maps the totals of a period to the API schema.
        func period(_ p: PeriodStats) -> Components.Schemas.Period {
            .init(movies: p.movies, series: p.series, episodes: p.episodes, minutes: p.minutes, unknownRuntime: p.unknownRuntime)
        }
        return .ok(.init(body: .json(.init(
            year: stats.year, period: period(stats.period), previous: stats.previous.map(period),
            chart: stats.chart.map {
                .init(label: $0.label, seriesMinutes: $0.seriesMinutes, movieMinutes: $0.movieMinutes, episodes: $0.episodes, movies: $0.movies)
            },
            services: stats.services.map {
                .init(service: $0.service.flatMap { Components.Schemas.Service(rawValue: $0.rawValue) }, minutes: $0.minutes,
                      episodes: $0.episodes, movies: $0.movies)
            },
            topSeries: stats.topSeries.map {
                .init(tmdbId: $0.tmdbID, name: $0.name, posterPath: $0.posterPath, episodes: $0.episodes, minutes: $0.minutes, rating: $0.rating)
            },
            longestMovies: stats.longestMovies.map(movie),
            mostWatchedMovies: stats.mostWatchedMovies.map(movie),
            mostWatchedEpisodes: stats.mostWatchedEpisodes.map {
                .init(tmdbId: $0.tmdbID, seriesName: $0.seriesName, posterPath: $0.posterPath, season: $0.season, number: $0.number,
                      name: $0.name, watches: $0.watches)
            },
            mostCompletedSeries: stats.mostCompletedSeries.map {
                .init(tmdbId: $0.tmdbID, name: $0.name, posterPath: $0.posterPath, completions: $0.completions, rating: $0.rating)
            },
            genres: stats.genres.compactMap { stat in
                Components.Schemas.Genre(rawValue: stat.genre.rawValue).map {
                    .init(genre: $0, seriesMinutes: stat.seriesMinutes, movieMinutes: stat.movieMinutes, series: stat.series, movies: stat.movies)
                }
            },
            total: period(stats.total), undated: period(stats.undated),
            years: stats.years.map { year in
                .init(year: year.year, stats: period(year.stats), months: year.months.map { .init(month: $0.month, stats: period($0.stats)) })
            },
            ratings: stats.ratings.map { .init(rating: $0.rating, movies: $0.movies, series: $0.series, minutes: $0.minutes) },
            missingRuntimeTitles: stats.missingRuntimeTitles))))
    }

    /// Handles `GET /api/v1/stats/review`: the „Jahresrückblick“ (year in review) from `YearReviewService`.
    /// - Parameter input: The generated operation input (optional query `year`).
    /// - Returns: `.ok` with the review.
    /// - Throws: `APIError.unauthorized` / `APIError.tokenExpired` without a valid bearer token, database errors.
    func getYearReview(_ input: Operations.getYearReview.Input) async throws -> Operations.getYearReview.Output {
        let user = try APIContext.requireUser()
        let request = try APIContext.request()
        let review = try await YearReviewService(db: request.db, today: request.watches.today())
            .review(userID: user.requireID(), year: input.query.year)
        /// Maps a title to the API schema.
        func title(_ t: ReviewTitle) -> Components.Schemas.ReviewTitle {
            .init(tmdbId: t.tmdbID, kind: t.kind == .movie ? .movie : .tv, name: t.name, posterPath: t.posterPath)
        }
        /// Maps the totals of a period to the API schema.
        func period(_ p: PeriodStats) -> Components.Schemas.Period {
            .init(movies: p.movies, series: p.series, episodes: p.episodes, minutes: p.minutes, unknownRuntime: p.unknownRuntime)
        }
        /// Maps a group of series to the API schema.
        func group(_ g: ReviewSeriesGroup) -> Components.Schemas.ReviewSeriesGroup {
            .init(count: g.count, titles: g.titles.map(title))
        }
        return .ok(.init(body: .json(.init(
            year: review.year, asOf: review.asOf, period: period(review.period), previous: review.previous.map(period),
            activeDays: review.activeDays, excludedViewings: review.excludedViewings, excludedDays: review.excludedDays,
            excludedDuplicates: review.excludedDuplicates,
            months: review.months, weekdays: review.weekdays,
            recordDay: review.recordDay.map {
                .init(date: $0.date, minutes: $0.minutes, episodes: $0.episodes, movies: $0.movies, main: title($0.main),
                      mainCount: $0.mainCount, others: $0.others)
            },
            streak: review.streak.map { .init(days: $0.days, from: $0.from, to: $0.to) },
            topSeries: review.topSeries.map {
                .init(tmdbId: $0.tmdbID, name: $0.name, posterPath: $0.posterPath, episodes: $0.episodes, minutes: $0.minutes, rating: $0.rating)
            },
            movies: review.movies.map {
                .init(tmdbId: $0.tmdbID, name: $0.name, posterPath: $0.posterPath, watches: $0.watches, minutes: $0.minutes, rating: $0.rating)
            },
            genres: review.genres.compactMap { stat in
                Components.Schemas.Genre(rawValue: stat.genre.rawValue).map {
                    .init(genre: $0, seriesMinutes: stat.seriesMinutes, movieMinutes: stat.movieMinutes, series: stat.series, movies: stat.movies)
                }
            },
            services: review.services.map {
                .init(service: $0.service.flatMap { Components.Schemas.Service(rawValue: $0.rawValue) }, minutes: $0.minutes,
                      episodes: $0.episodes, movies: $0.movies)
            },
            ratings: review.ratings.map {
                .init(count: $0.count, average: $0.average, bestRating: $0.bestRating, best: $0.best.map(title))
            },
            rewatch: .init(count: review.rewatch.count, minutes: review.rewatch.minutes, top: review.rewatch.top.map(title)),
            oldest: review.oldest.map { .init(title: title($0.title), year: $0.year) },
            topDecade: review.topDecade,
            newSeries: group(review.newSeries), finishedSeries: group(review.finishedSeries),
            binges: review.binges.map {
                .init(title: title($0.title), season: $0.season, episodes: $0.episodes, days: $0.days, from: $0.from, to: $0.to)
            },
            fresh: review.fresh.map { .init(count: $0.count, of: $0.of, top: $0.top.map(title), topCount: $0.topCount) }))))
    }
}
