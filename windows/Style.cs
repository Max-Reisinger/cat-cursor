using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Reflection;

// Member names match the Mac app's styles.json, so styles can be shared between the two.
enum Animal { cat, fox, bunny, bear, dog, picture, tiger, lion, maltese, golden }
enum Pattern { solid, tabby, tuxedo, patches, points, spots }
enum Accessory { none, collar, bow, santa }

/// Everything that makes one character look different from another. Colours are "RRGGBB".
sealed class Style
{
    public string id = Guid.NewGuid().ToString().ToUpperInvariant(), name = "Midnight";
    public Animal animal = Animal.cat;
    public Pattern pattern = Pattern.solid;
    public string fur = "0C0D11", fur2 = "2A2A2A", eye = "F9BE38", pupil = "07080A";
    public float pupilSize = 0.72f, eyeSize = 1;
    public string outline = "FFFFFF";
    public float outlineWidth = 1;
    public string inner = "3C2A30";
    public bool nose = false;
    public string accent = "E5B437";
    public Accessory accessory = Accessory.none;
    public string accessoryColor = "D8392F";
    public float chub = 1, head = 1, ears = 1, tail = 1, fluff = 1;
    public string word = "MEOW!", emoji = "\U0001F438", imageFile = null;

    public static string[] AnimalLabels => Enum.GetNames(typeof(Animal)).Select(n => Lang.L("animal." + n)).ToArray();
    public static string[] PatternLabels => Enum.GetNames(typeof(Pattern)).Select(n => Lang.L("pattern." + n)).ToArray();
    public static string[] AccessoryLabels => Enum.GetNames(typeof(Accessory)).Select(n => Lang.L("wear." + n)).ToArray();
    public static string Word(Animal a) => new[] { "MEOW!", "YIP!", "SQUEAK!", "ROAR!", "WOOF!", "HEY!", "RAWR!", "ROAR!", "WOOF!", "WOOF!" }[(int)a];

    public static readonly Style[] Builtins = {
        new Style { id = "midnight" },
        new Style { id = "marmalade", name = "Marmalade", pattern = Pattern.tabby, fur = "F08C2E", fur2 = "B9531A", eye = "FFFFFF", pupil = "1A1210", pupilSize = 0.84f, inner = "F6B07A" },
        new Style { id = "tuxedo", name = "Tuxedo", pattern = Pattern.tuxedo, fur = "17181C", fur2 = "FBFAF6", eye = "8CCB5E", pupil = "0B0B0B", pupilSize = 0.7f, outline = "D9DCE3", inner = "E9A7A7", nose = true, accessory = Accessory.bow },
        new Style { id = "calico", name = "Calico", pattern = Pattern.patches, fur = "FBF5EA", fur2 = "E58A3A", eye = "5B9E6B", pupil = "171310", pupilSize = 0.74f, outline = "C9BBA6", inner = "F2B6AC", nose = true },
        new Style { id = "siamese", name = "Siamese", pattern = Pattern.points, fur = "EFE2CC", fur2 = "4A382F", eye = "6FB6E8", pupil = "14202B", pupilSize = 0.62f, inner = "6B5145" },
        new Style { id = "smoke", name = "Smoke", pattern = Pattern.tabby, fur = "8E97A3", fur2 = "59626F", eye = "F2D24B", pupil = "15181C", pupilSize = 0.66f, inner = "C8A3A6", nose = true, accessory = Accessory.collar, chub = 1.1f },
        new Style { id = "santa", name = "Santa Paws", accessory = Accessory.santa },
        // Big cats: Tigers & Lions with species-specific behaviors and sounds.
        new Style { id = "tiger", name = "Tiger", animal = Animal.tiger, pattern = Pattern.tabby, fur = "F28D28", fur2 = "1E1918", eye = "FFC840", pupil = "14100E", pupilSize = 0.70f, inner = "E89B82", nose = true, accent = "F28D28", chub = 1.06f, word = "RAWR!" },
        new Style { id = "whitetiger", name = "White Tiger", animal = Animal.tiger, pattern = Pattern.tabby, fur = "F4F2EE", fur2 = "25272E", eye = "68C7F0", pupil = "101620", pupilSize = 0.68f, outline = "DCE2EC", inner = "EFA8AC", nose = true, accent = "68C7F0", chub = 1.06f, word = "RAWR!" },
        new Style { id = "lion", name = "Lion", animal = Animal.lion, pattern = Pattern.solid, fur = "F0B856", fur2 = "8D4A1F", eye = "F7B733", pupil = "19120D", pupilSize = 0.70f, inner = "E6A77C", nose = true, accent = "E5A82E", chub = 1.05f, word = "ROAR!" },
        new Style { id = "whitelion", name = "White Lion", animal = Animal.lion, pattern = Pattern.solid, fur = "F6EFE2", fur2 = "C89B54", eye = "E8AE38", pupil = "1B1510", pupilSize = 0.68f, outline = "E5DEC9", inner = "EAB49A", nose = true, accent = "D9A542", chub = 1.05f, word = "ROAR!" },
        // Line Puppies: Maltese & Golden Retriever comic duo!
        new Style { id = "maltese", name = "Line Puppy", animal = Animal.maltese, pattern = Pattern.solid, fur = "FFFFFF", fur2 = "1B1919", eye = "1B1919", pupil = "1B1919", pupilSize = 0.72f, outline = "FFFFFF", inner = "FF9FB0", nose = true, accent = "FA5C75", chub = 1.05f, word = "WOOF!" },
        new Style { id = "golden", name = "Golden Puppy", animal = Animal.golden, pattern = Pattern.solid, fur = "D9C2A3", fur2 = "1B1919", eye = "1B1919", pupil = "1B1919", pupilSize = 0.72f, outline = "FFFFFF", inner = "F6968D", nose = true, accent = "FA5C75", accessory = Accessory.collar, accessoryColor = "E86458", chub = 1.06f, word = "WOOF!" },
    };
    /// What people read. A style is saved with its English words, and words somebody typed are never translated.
    public string Title { get { var b = Builtins.FirstOrDefault(x => x.id == id); return b != null && b.name == name ? Lang.L("style." + id) : name; } }
    public string Says => Words.TryGetValue(word ?? "", out var k) ? Lang.L("word." + k) : word;
    static readonly Dictionary<string, string> Words = new Dictionary<string, string> { ["MEOW!"] = "meow", ["YIP!"] = "yip", ["SQUEAK!"] = "squeak", ["ROAR!"] = "roar", ["RAWR!"] = "rawr", ["WOOF!"] = "woof", ["HEY!"] = "hey", ["RIBBIT!"] = "ribbit", ["ZAP!"] = "zap", ["FWOOSH!"] = "fwoosh", ["BRRR!"] = "brrr", ["BOOM!"] = "boom", ["POOF!"] = "poof", ["TA-DA!"] = "tada" };
    public bool IsBuiltin => Builtins.Any(b => b.id == id);
    public Style Copy() => (Style)MemberwiseClone();

    static readonly FieldInfo[] Fields = typeof(Style).GetFields(BindingFlags.Public | BindingFlags.Instance);
    /// Every setting in one string: used to compare styles and to name cached pictures.
    public string Key => string.Join("|", Fields.Select(f => Convert.ToString(f.GetValue(this), System.Globalization.CultureInfo.InvariantCulture)));

    public Dictionary<string, object> ToJson()
    {
        var d = new Dictionary<string, object>();
        foreach (var f in Fields)
        {
            var v = f.GetValue(this);
            if (v == null) continue;
            d[f.Name] = v is Pattern p ? (int)p : v is Enum ? v.ToString() : v;
        }
        return d;
    }
    public static Style FromJson(IDictionary<string, object> d)
    {
        var s = new Style();
        foreach (var f in Fields)
        {
            if (!d.TryGetValue(f.Name, out var v) || v == null) continue;
            if (f.FieldType.IsEnum) { var e = Enum.Parse(f.FieldType, Convert.ToString(v)); if (Enum.IsDefined(f.FieldType, e)) f.SetValue(s, e); }
            else if (f.FieldType == typeof(float)) { var x = Convert.ToSingle(v); if (!float.IsNaN(x) && !float.IsInfinity(x)) f.SetValue(s, x); }
            else f.SetValue(s, Convert.ChangeType(v, f.FieldType));
        }
        return s;
    }

    static readonly Random R = new Random();
    static double In(double a, double b) => a + (b - a) * R.NextDouble();
    static T Pick<T>(params T[] l) => l[R.Next(l.Length)];
    public static Style Surprise()
    {
        var animal = Pick(Animal.cat, Animal.cat, Animal.tiger, Animal.lion, Animal.maltese, Animal.golden);
        var s = new Style { name = Pick(Lang.L("surprise.names").Split(',', '，', '、').Select(x => x.Trim()).Where(x => x != "").DefaultIfEmpty("Biscuit").ToArray()), animal = animal };
        s.word = Word(s.animal); s.pattern = animal == Animal.tiger ? Pattern.tabby : (animal == Animal.lion || animal == Animal.maltese || animal == Animal.golden ? Pattern.solid : (Pattern)R.Next(6));
        double h = In(0, 1); bool dark = R.Next(2) == 0;
        s.fur = Hsb(h, In(0.15, 0.7), dark ? In(0.1, 0.35) : In(0.75, 1));
        s.fur2 = Hsb(h + In(-0.08, 0.08), In(0.2, 0.7), dark ? In(0.6, 1) : In(0.3, 0.6));
        s.eye = Hsb(h + 0.5, 0.65, 0.95); s.pupil = "101010"; s.pupilSize = (float)In(0.6, 0.85);
        s.inner = Hsb(0.98, 0.3, 0.92); s.nose = R.Next(2) == 0; s.accent = s.eye;
        s.accessory = (Accessory)R.Next(4); s.accessoryColor = Hsb(h + 0.35, 0.75, 0.85);
        s.chub = (float)In(0.88, 1.22); s.head = (float)In(0.9, 1.15); s.ears = (float)In(0.8, 1.25); s.tail = (float)In(0.7, 1.2);
        s.fluff = (float)In(0.9, 1.9);
        return s;
    }
    static string Hsb(double h, double s, double b)
    {
        h = (h - Math.Floor(h)) * 6;
        double F(double n) { double k = (n + h) % 6; return b - b * s * Math.Max(0, Math.Min(Math.Min(k, 4 - k), 1)); }
        return Hex((int)Math.Round(F(5) * 255), (int)Math.Round(F(3) * 255), (int)Math.Round(F(1) * 255));
    }
    public static string Hex(int r, int g, int b) => $"{r:X2}{g:X2}{b:X2}";
    public static Color Rgb(string hex, double alpha = 1)
    {
        int.TryParse(hex, System.Globalization.NumberStyles.HexNumber, null, out var v);
        return Color.FromArgb((int)(Math.Max(0, Math.Min(1, alpha)) * 255), v >> 16 & 255, v >> 8 & 255, v & 255);
    }
    public static V4 Vec(string hex) { var c = Rgb(hex); return new V4(c.R / 255f, c.G / 255f, c.B / 255f, 1); }
}
