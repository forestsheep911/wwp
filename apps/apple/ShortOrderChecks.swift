import Foundation
@main struct OrderCheck {
 static func main() throws {
  let work = try JSONDecoder().decode(Work.self, from: Data(#"""
  {"assetKey":"work","title":"顶级差距","metadata":{"catalogSection":"extras"},"variants":[
    {"assetKey":"chapter","label":"第83-85集","metadata":{"chapters":[{"episodeNumber":83,"startSeconds":0},{"episodeNumber":84,"startSeconds":60}]}},
    {"assetKey":"first","label":"第01–33集合并版"},
    {"assetKey":"second","label":"第34–59集合并版"},
    {"assetKey":"extra","label":"番外 第1-3集"}]}
  """#.utf8))
  let rows = work.shortEpisodes
  precondition(rows.map(\.key) == ["first", "second", "chapter", "chapter", "extra"])
  precondition(rows[0].number == 1 && rows[0].label == "第01–33集合并版" && rows[0].start == 0)
  precondition(rows[1].number == 34 && rows[1].label == "第34–59集合并版")
  precondition(work.shortEpisode(at: 20, in: "first")?.label == "第01–33集合并版")
  precondition(Work.ShortEpisode.matching("12", in: rows).map(\.key) == ["first"])
  precondition(Work.ShortEpisode.range("第３４－５９集") == 34...59)
  precondition(Work.ShortEpisode.range("第33-1集") == nil && Work.ShortEpisode.range("番外第1-3集") == nil)
  print("Native short drama range ordering and labels passed")
 }
}
