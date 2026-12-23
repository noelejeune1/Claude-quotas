// Tests sans interface : ClaudeQuota.exe --selftest (code de sortie 0 si tout passe).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;

partial class Bar
{
    public static int SelfTest()
    {
        int failures = 0;
        Action<bool, string> check = (ok, name) => { Console.WriteLine((ok ? "ok     " : "ÉCHEC  ") + name); if (!ok) failures++; };

        // Réponse de « /usage »
        var day = DateTime.Today.AddDays(2);
        var w = Data.ParseUsage("Current session: 4% used · 18m of 5h · resets " + day.ToString("MMM d", CultureInfo.InvariantCulture) + ", 7pm (Europe/Paris)\n" +
                                "Current week (all models): 15.5% used · day 4 of 7\n");
        check(w[0] != null && w[0].Percent == 4 && w[0].At == day.AddHours(19), "session : pourcentage et heure de remise à zéro");
        check(w[1] != null && w[1].Percent == 15.5 && w[1].At == null, "semaine sans heure de remise à zéro");
        var none = Data.ParseUsage("You are using an API key.");
        check(none[0] == null && none[1] == null, "réponse sans limite : rien n'est inventé");

        // Journaux : la dernière version d'un message l'emporte, une ligne abîmée est ignorée
        var dir = Path.Combine(Path.GetTempPath(), "cq-test-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(Path.Combine(dir, "projet"));
        Func<int, string> line = output => "{\"timestamp\":\"" + DateTime.UtcNow.ToString("o") + "\",\"sessionId\":\"s1\",\"cwd\":\"C:\\\\code\\\\demo\",\"requestId\":\"r1\"," +
            "\"message\":{\"id\":\"m1\",\"model\":\"claude-sonnet-5\",\"usage\":{\"input_tokens\":10,\"output_tokens\":" + output + ",\"cache_read_input_tokens\":5}}}";
        File.WriteAllLines(Path.Combine(dir, "projet", "s1.jsonl"), new[] { line(1), "{\"usage\" abîmé", line(20) });
        var entries = Data.Scan(DateTime.Now.AddDays(-1), dir);
        check(entries.Count == 1 && entries[0].Total == 35, "un message répété ne compte qu'une fois");
        check(entries.Count == 1 && entries[0].Model == "Sonnet" && entries[0].Project == "demo", "modèle et projet");
        Directory.Delete(dir, true);

        // Historique : un total ne recule jamais
        var bar = new Bar { SnapshotMode = true };
        bar.history = new List<Kept>();
        bar.Remember(entries);
        foreach (var e in entries) e.Output = 1;
        bar.Remember(entries);
        check(bar.history.Count == 1 && Total(bar.history[0]) == 35, "historique conservé quand les journaux diminuent");

        check(Tok(950) == "950" && Tok(12400) == "12k" && Tok(2300000) == "2.3M", "écriture des tokens");
        check(Until(new Window5 { At = DateTime.Now.AddMinutes(119.5) }) == "1 h 59", "temps avant remise à zéro");

        Console.WriteLine(failures == 0 ? "Tous les tests passent." : failures + " échec(s).");
        return failures;
    }
}
