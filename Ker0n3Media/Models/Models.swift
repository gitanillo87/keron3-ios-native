import Foundation

struct TMDBListResponse: Codable {
    let page: Int?
    let results: [TMDBItem]
    let totalPages: Int?
    let totalResults: Int?
    enum CodingKeys: String, CodingKey { case page, results; case totalPages = "total_pages"; case totalResults = "total_results" }
}

struct TMDBItem: Codable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let mediaType: String?
    let genreIds: [Int]?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case voteAverage = "vote_average"
        case mediaType = "media_type"
        case genreIds = "genre_ids"
    }

    var displayTitle: String { title ?? name ?? "Sin título" }
    var year: String { String((releaseDate ?? firstAirDate ?? "").prefix(4)) }
    var kind: String { if mediaType == "movie" || mediaType == "tv" { return mediaType! } ; return (firstAirDate != nil ? "tv" : "movie") }
}

struct TMDBDetail: Codable {
    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let runtime: Int?
    let numberOfSeasons: Int?
    let genres: [TMDBGenre]?
    let seasons: [TMDBSeason]?
    let credits: TMDBCredits?
    let videos: TMDBVideos?
    let recommendations: TMDBListResponse?
    let similar: TMDBListResponse?
    let externalIds: TMDBExternalIds?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, runtime, genres, seasons, credits, videos, recommendations, similar
        case posterPath = "poster_path"; case backdropPath = "backdrop_path"; case releaseDate = "release_date"
        case firstAirDate = "first_air_date"; case voteAverage = "vote_average"; case numberOfSeasons = "number_of_seasons"
        case externalIds = "external_ids"
    }
    var displayTitle: String { title ?? name ?? "Sin título" }
    var year: String { String((releaseDate ?? firstAirDate ?? "").prefix(4)) }
}

struct TMDBGenre: Codable, Hashable { let id: Int; let name: String }
struct TMDBCredits: Codable { let cast: [TMDBPerson]?; let crew: [TMDBPerson]? }
struct TMDBPerson: Codable, Hashable, Identifiable {
    let id: Int?
    let name: String?
    let job: String?
    let character: String?
    let profilePath: String?
    enum CodingKeys: String, CodingKey { case id, name, job, character; case profilePath = "profile_path" }
}
struct TMDBVideos: Codable { let results: [TMDBVideo]? }
struct TMDBVideo: Codable, Hashable { let key: String?; let site: String?; let type: String?; let name: String? }
struct TMDBExternalIds: Codable { let imdbId: String?; enum CodingKeys: String, CodingKey { case imdbId = "imdb_id" } }
struct TMDBSeason: Codable, Identifiable, Hashable { let id: Int?; let seasonNumber: Int; let name: String?; let posterPath: String?; let episodeCount: Int?; let airDate: String?; let overview: String?
    enum CodingKeys: String, CodingKey { case id; case seasonNumber = "season_number"; case name; case posterPath = "poster_path"; case episodeCount = "episode_count"; case airDate = "air_date"; case overview }
}
struct TMDBSeasonDetail: Codable { let episodes: [TMDBEpisode]? }
struct TMDBEpisode: Codable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let overview: String?
    let stillPath: String?
    let episodeNumber: Int
    let seasonNumber: Int
    let airDate: String?
    let runtime: Int?
    enum CodingKeys: String, CodingKey { case id, name, overview, runtime; case stillPath = "still_path"; case episodeNumber = "episode_number"; case seasonNumber = "season_number"; case airDate = "air_date" }
}

struct TMDBPersonDetail: Codable, Identifiable {
    let id: Int
    let name: String?
    let biography: String?
    let profilePath: String?
    let birthday: String?
    let placeOfBirth: String?
    let knownForDepartment: String?
    enum CodingKeys: String, CodingKey {
        case id, name, biography, birthday
        case profilePath = "profile_path"
        case placeOfBirth = "place_of_birth"
        case knownForDepartment = "known_for_department"
    }
}

struct TMDBPersonCredits: Codable {
    let cast: [TMDBPersonCredit]?
    let crew: [TMDBPersonCredit]?
}

struct TMDBPersonCredit: Codable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let name: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let mediaType: String?
    let character: String?
    let job: String?
    let popularity: Double?
    enum CodingKeys: String, CodingKey {
        case id, title, name, character, job, popularity
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case voteAverage = "vote_average"
        case mediaType = "media_type"
    }
    var displayTitle: String { title ?? name ?? "Sin t?tulo" }
    var year: String { String((releaseDate ?? firstAirDate ?? "").prefix(4)) }
    var kind: String {
        if mediaType == "movie" || mediaType == "tv" { return mediaType! }
        return (firstAirDate != nil || name != nil && title == nil) ? "tv" : "movie"
    }
    func asItem() -> TMDBItem {
        TMDBItem(id: id, title: title, name: name, overview: nil, posterPath: posterPath, backdropPath: backdropPath, releaseDate: releaseDate, firstAirDate: firstAirDate, voteAverage: voteAverage, mediaType: mediaType ?? kind, genreIds: nil)
    }
}
struct CatalogDef: Codable, Hashable {
    let key: String
    let label: String
    let kind: String
    let ep: String
    let extra: [String:String]?
}
struct CatalogGroup: Codable, Hashable { let name: String; let keys: [String] }
struct CatalogFile: Codable { let lists: [CatalogDef]; let groups: [CatalogGroup] }

struct SourceItem: Identifiable, Hashable {
    let id = UUID()
    let provider: String
    let addon: String
    let title: String
    let quality: String
    let resolution: Int
    let sizeGB: Double
    let seeders: Int
    let spanish: Bool
    let url: String
    let infoHash: String
}

struct FavoriteItem: Codable, Identifiable, Hashable {
    var id: String { "\(kind):\(tmdbId)" }
    let kind: String
    let tmdbId: Int
    let title: String
    let posterPath: String
    let year: String
}

struct HistoryItem: Codable, Identifiable, Hashable {
    var id: String { "\(kind):\(tmdbId)" }
    let kind: String
    let tmdbId: Int
    let title: String
    let posterPath: String
    let year: String
    let at: Date
}
