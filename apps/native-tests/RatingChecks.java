import java.nio.charset.StandardCharsets;
import java.util.*;
import kotlin.Pair;
import local.wwp.cinema.FilmScore;

class RatingChecks {
    static String decode(String text) {
        return new String(Base64.getDecoder().decode(text), StandardCharsets.UTF_8);
    }

    public static void main(String[] args) {
        int count = 0;
        try (var input = new Scanner(System.in, StandardCharsets.UTF_8)) {
            while (input.hasNextLine()) {
                String[] fields = input.nextLine().split("\t", -1);
                var candidates = new ArrayList<Pair<String, String>>();
                for (int i = 1; i < fields.length; i += 2)
                    candidates.add(new Pair<>(decode(fields[i]), decode(fields[i + 1])));
                var result = FilmScore.INSTANCE.calculate(candidates);
                if (!fields[0].equals(String.valueOf(result.getScore())))
                    throw new AssertionError("Rating mismatch " + count);
                count++;
            }
        }
        if (count == 0) throw new AssertionError("No input");
        System.out.println("Android matched web ratings for " + count + " cases");
    }
}
