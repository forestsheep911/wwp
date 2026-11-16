import type { SearchResult } from "./index.js";

const childrenBrowseRatings = new Set([
  "G", "PG", "PG-13",
  "TV-Y", "TV-Y7", "TV-G", "TV-PG",
  "GB:PG", "GB:12A", "JP:G", "JP:PG-12"
]);

export function isChildrenBrowseEligible(result: SearchResult): boolean {
  const metadata = result.metadata;
  const age = metadata?.effectiveMinimumAge;
  const riskTags = metadata?.contentRiskTags;
  if (typeof age !== "number" || !Number.isInteger(age) || age < 0 || age >= 14) {
    return false;
  }
  if (!Array.isArray(riskTags) || riskTags.length !== 1 || riskTags[0] !== "儿童友好") {
    return false;
  }

  if (metadata?.ratingLevel !== undefined && !Array.isArray(metadata.ratingLevel)) {
    return false;
  }

  const omdbRating = metadata?.external?.omdb?.rated;
  const ratings = [...(metadata?.ratingLevel ?? [])];
  if (omdbRating !== undefined) {
    ratings.push(omdbRating);
  }
  return ratings.length > 0 && ratings.every(
    (rating) => typeof rating === "string" && childrenBrowseRatings.has(rating.trim().toUpperCase())
  );
}
