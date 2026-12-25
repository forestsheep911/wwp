// The artwork is drawn from the bundled sample clips. No remote images or account data.
const films = [
  ["极夜之湖", "lake", "风景", { ratings: [{label:"Douban",value:"9.2"}, {label:"IMDb",value:"8.0"}],
    external: {omdb: {ratings: [{label:"RT",value:"86%"}], metascore:"79", imdbRating:"9.9"}} }],
  ["日落之前，我们沿着海岸线走了很久", "sunset", "旅行", { external:{omdb:{imdbRating:"8.7"}} }],
  ["双环星", "rings", "科幻", {ratings:[{label:"豆瓣",value:"7.9"}, {label:"RT",value:"N/A"}]}],
  ["远方来信", null, "剧情", {}],
  ["蓝色时刻", "lake", "纪录片", {ratings:[{label:"Meta",value:"74/100"}]}],
  ["穿越山谷", "sunset", "探险", {ratings:[{label:"烂番茄",value:"92%"}]}],
  ["回声", "rings", "音乐", {ratings:[{label:"IMDb",value:"N/A"},{label:"imdb",value:"6.5/10"}]}],
  ["海上日记", "lake", "自然", {ratings:[{label:"Douban",value:"0"}]}],
  ["漫长的夏天", "sunset", "剧情", {ratings:[{label:"IMDb",value:"9.25"}]}]
];

export const showcase = films.map(([title, image, genre, metadata], i) => ({
  title, assetKey: "sample-" + i, publicId: "w_sample_" + i, durationLabel: "24 秒",
  summary: i ? "短片放映 · " + title : "夜色降临，山谷静了下来。月亮越过群峰，照亮湖面。",
  metadata: { year: String(2026 - i), genres: [genre], posters: image ? [{url:"/api/posters/" + image}] : [], ...metadata }
}));
