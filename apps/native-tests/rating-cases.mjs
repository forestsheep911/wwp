// Run with node --import tsx. Emit only rating inputs, never source URLs, titles or keys.
import {readFileSync} from "node:fs";
import {calculateCompositeRatingForResult} from "../web/src/cinema/composite-rating.ts";
import {showcase} from "./showcase.mjs";

const cases = [...showcase,
  {metadata:{ratings:[{label:"IMDb",value:"56"},{label:"Meta Critic",value:"88"}]}},
  {metadata:{ratings:[{label:"RT",value:"112%"}]}},
  {metadata:{ratings:[{label:"IMDb",value:"8"},{label:"IMDb",value:"5"}]}},
  {metadata:{ratings:[{label:"other",value:"85"}]}},
  {}
];
const path = process.argv.slice(2).find(arg => arg !== "--jvm");
if (path) {
  const {entries} = JSON.parse(readFileSync(path, "utf8"));
  for (const {result} of Object.values(entries)) cases.push(result);
}
const vectors = cases.map((result, i) => {
  const metadata = result.metadata ?? {};
  const {ratings, imdbRating, metascore} = metadata.external?.omdb ?? {};
  const pairs = values => values?.map(({label, value}) => ({label, value}));
  return {
    film: {assetKey:String(i), title:"Test", metadata:{ratings:pairs(metadata.ratings),
      external:{omdb:{ratings:pairs(ratings), imdbRating, metascore}}}},
    score: calculateCompositeRatingForResult(result)?.score ?? null
  };
});
if (process.argv.includes("--jvm")) {
  for (const {film,score} of vectors) {
    const omdb = film.metadata.external.omdb;
    const values = [...(film.metadata.ratings ?? []), ...(omdb.ratings ?? [])];
    if (omdb.imdbRating) values.push({label:"IMDb", value:omdb.imdbRating});
    if (omdb.metascore) values.push({label:"Metacritic", value:omdb.metascore});
    const fields = values.flatMap(({label,value}) => [label,value]).map(v => Buffer.from(v ?? "").toString("base64"));
    console.log([String(score), ...fields].join("\t"));
  }
} else console.log(JSON.stringify(vectors));
