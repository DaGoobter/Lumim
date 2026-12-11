using System.Globalization;
using System.Text.Json;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Controller.Library;
using Microsoft.Data.Sqlite;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.HuefinDJ.Rewind;

/// <summary>One play of something, from the Playback Reporting plugin's history or Huefin's own log.</summary>
public sealed record Play(DateTime Date, Guid UserId, Guid ItemId, string ItemType, string ItemName, string Client, string Device, int Seconds);

/// <summary>
/// Huefin Rewind: each person's year of watching, worked out on the server so every Huefin app shows the same recap.
/// Uses the full play history (Playback Reporting plugin, or Huefin's own log when that plugin isn't installed) and,
/// for the part of the year before that history starts, each title's last-played date (marked as an estimate).
/// People choose whether to share; only sharers appear by name to others (watch twin, awards).
/// </summary>
public sealed class RewindService
{
    private readonly ILibraryManager library;
    private readonly IUserManager users;
    private readonly IUserDataManager userData;
    private readonly ILogger<RewindService> log;
    private readonly SemaphoreSlim gate = new(1, 1);
    private readonly Dictionary<int, (DateTime At, YearData Data)> cache = new();
    private readonly Dictionary<Guid, Meta?> metaCache = new();

    public RewindService(ILibraryManager library, IUserManager users, IUserDataManager userData, ILogger<RewindService> log)
    {
        this.library = library;
        this.users = users;
        this.userData = userData;
        this.log = log;
    }

    private static string PluginData => Plugin.Instance!.DataFolderPath;
    private static string SharingPath => Path.Combine(PluginData, "rewind-sharing.json");
    public static string OwnLogPath => Path.Combine(PluginData, "rewind-plays.jsonl");
    private static string PlaybackReportingDb => Path.Combine(Plugin.JellyfinDataPath, "playback_reporting.db");

    // ---------------------------------------------------------------- sharing

    public bool IsSharing(Guid user) => LoadSharing().TryGetValue(user.ToString("N"), out var s) && s;

    public void SetSharing(Guid user, bool share)
    {
        lock (SharingPath)
        {
            var all = LoadSharing();
            all[user.ToString("N")] = share;
            Directory.CreateDirectory(PluginData);
            System.IO.File.WriteAllText(SharingPath, JsonSerializer.Serialize(all));
        }
        lock (cache) { cache.Clear(); }
    }

    private static Dictionary<string, bool> LoadSharing()
    {
        try
        {
            return System.IO.File.Exists(SharingPath)
                ? JsonSerializer.Deserialize<Dictionary<string, bool>>(System.IO.File.ReadAllText(SharingPath)) ?? new()
                : new();
        }
        catch (JsonException) { return new(); }
    }

    // ---------------------------------------------------------------- the recap

    public async Task<RewindResult> GetAsync(Guid userId, int year)
    {
        var data = await GetYearAsync(year).ConfigureAwait(false);
        var sharing = LoadSharing();
        bool Shares(Guid id) => sharing.TryGetValue(id.ToString("N"), out var s) && s;

        data.People.TryGetValue(userId, out var me);
        me ??= new Person(userId);
        var r = Personal(me, year);
        r.EstimatedBefore = data.EstimatedBefore?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        r.Sharing = Shares(userId);

        // Server-wide numbers (nobody named).
        var active = data.People.Values.Where(p => p.Minutes >= 1).ToList();
        var showTotals = new Dictionary<string, (string Id, string Name, double Min)>();
        var movieTotals = new Dictionary<string, (string Id, string Name, double Min)>();
        foreach (var p in active)
        {
            foreach (var s in p.Shows.Values) { Add(showTotals, s.Key, s.Id, s.Name, s.Minutes); }
            foreach (var m in p.Movies.Values) { Add(movieTotals, m.Key, m.Id, m.Name, m.Minutes); }
        }
        r.Server = new ServerStats
        {
            People = active.Count,
            Hours = (int)Math.Round(active.Sum(p => p.Minutes) / 60),
            TopShow = showTotals.Values.OrderByDescending(v => v.Min).Select(v => new Ref { Id = v.Id, Name = v.Name }).FirstOrDefault(),
            TopMovie = movieTotals.Values.OrderByDescending(v => v.Min).Select(v => new Ref { Id = v.Id, Name = v.Name }).FirstOrDefault(),
        };
        if (active.Count >= 3 && me.Minutes >= 1)
        {
            var others = active.Where(p => p.UserId != userId).ToList();
            r.Percentile = (int)Math.Floor(100.0 * others.Count(p => p.Minutes < me.Minutes) / others.Count);
        }

        // Named parts: only between people who chose to share.
        if (r.Sharing)
        {
            var sharers = active.Where(p => Shares(p.UserId)).ToList();
            var mine = me.TitleKeys();
            Person? twin = null;
            var best = 0;
            foreach (var p in sharers.Where(p => p.UserId != userId))
            {
                var n = p.TitleKeys().Keys.Count(mine.ContainsKey);
                if (n > best) { best = n; twin = p; }
            }
            if (twin != null)
            {
                var theirs = twin.TitleKeys();
                r.Twin = new Twin
                {
                    Name = NameOf(twin.UserId),
                    Titles = mine.Where(kv => theirs.ContainsKey(kv.Key))
                        .OrderByDescending(kv => kv.Value.Weight + theirs[kv.Key].Weight)
                        .Take(3).Select(kv => new Ref { Id = kv.Value.Id, Name = kv.Value.Name }).ToList(),
                    Shared = best,
                };
            }
            if (sharers.Count >= 2)
            {
                void Award(string title, Func<Person, double> score, Func<Person, string> detail)
                {
                    var win = sharers.OrderByDescending(score).First();
                    if (score(win) <= 0) { return; }
                    r.Awards.Add(new Award { Title = title, Name = NameOf(win.UserId), Detail = detail(win), You = win.UserId == userId });
                }
                Award("Most hours", p => p.Minutes, p => $"{Math.Round(p.Minutes / 60)} hours");
                Award("Biggest binge", p => p.Binge?.Episodes ?? 0, p => $"{p.Binge!.Episodes} episodes of {p.Binge.Name} in one day");
                Award("Movie buff", p => p.Movies.Count, p => $"{p.Movies.Count} movies");
                Award("Night owl", p => p.LatePlays, p => $"{p.LatePlays} late-night plays");
                Award("Explorer", p => p.Genres.Count, p => $"{p.Genres.Count} different genres");
            }
            r.Sharers = sharers.Count;
        }
        return r;

        static void Add(Dictionary<string, (string, string, double)> d, string key, string id, string name, double min)
        {
            d[key] = d.TryGetValue(key, out var v) ? (v.Item1, v.Item2, v.Item3 + min) : (id, name, min);
        }
    }

    /// <summary>Everyone on the server (IUserManager's list moved between Jellyfin versions, so look it up by name).</summary>
    private List<Guid> AllUserIds()
    {
        var t = users.GetType();
        var list = t.GetProperty("Users")?.GetValue(users) ?? t.GetMethod("GetUsers", Type.EmptyTypes)?.Invoke(users, null);
        var ids = new List<Guid>();
        if (list is System.Collections.IEnumerable e)
        {
            foreach (var o in e)
            {
                if (o?.GetType().GetProperty("Id")?.GetValue(o) is Guid g) { ids.Add(g); }
            }
        }
        return ids;
    }

    private string NameOf(Guid id)
    {
        try { return users.GetUserById(id)?.Username ?? "Someone"; }
        catch (Exception) { return "Someone"; }
    }

    private static RewindResult Personal(Person p, int year)
    {
        var r = new RewindResult
        {
            Year = year,
            Minutes = (int)Math.Round(p.Minutes),
            Movies = p.Movies.Count,
            Episodes = p.Episodes.Count,
            Shows = p.Shows.Count,
            Rewatches = p.Plays.Count(kv => kv.Value >= 2),
            LiveMinutes = (int)Math.Round(p.LiveMinutes),
            Months = p.Months.Select(m => (int)Math.Round(m)).ToArray(),
            TopShows = p.Shows.Values.OrderByDescending(s => s.Minutes).Take(5)
                .Select(s => new Top { Id = s.Id, Name = s.Name, Count = s.Episodes.Count, Minutes = (int)Math.Round(s.Minutes) }).ToList(),
            TopMovies = p.Movies.Values.OrderByDescending(m => m.Plays).ThenByDescending(m => m.Minutes).Take(5)
                .Select(m => new Top { Id = m.Id, Name = m.Name, Count = m.Plays, Minutes = (int)Math.Round(m.Minutes) }).ToList(),
            TopGenres = p.Genres.OrderByDescending(kv => kv.Value).Take(5).Select(kv => new GenreCount { Name = kv.Key, Count = kv.Value }).ToList(),
            LateNightPercent = p.AllPlays == 0 ? 0 : (int)Math.Round(100.0 * p.LatePlays / p.AllPlays),
            FavoriteDevice = p.Devices.OrderByDescending(kv => kv.Value).Select(kv => kv.Key).FirstOrDefault(),
        };
        r.Titles = r.Movies + r.Episodes;
        if (p.Days.Count > 0)
        {
            var d = p.Days.OrderByDescending(kv => kv.Value.Minutes).First();
            r.BusiestDay = new Day { Date = d.Key.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture), Minutes = (int)Math.Round(d.Value.Minutes), Titles = d.Value.Titles.Count };
        }
        if (p.Binge != null && p.Binge.Episodes >= 3)
        {
            r.Binge = new Binge { Id = p.Binge.Id, Name = p.Binge.Name, Episodes = p.Binge.Episodes, Date = p.Binge.Date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) };
        }
        if (p.First != null) { r.First = p.First; }
        r.Persona = Persona(p, r);
        return r;
    }

    private static PersonaInfo Persona(Person p, RewindResult r)
    {
        if (r.Titles == 0) { return new PersonaInfo { Name = "A Fresh Start", Blurb = "Next year's recap starts with whatever you press play on next." }; }
        if (r.LateNightPercent >= 35) { return new PersonaInfo { Name = "The Night Owl", Blurb = $"{r.LateNightPercent}% of your watching happened after 10 pm. Sleep is overrated." }; }
        if (r.Binge != null && r.Binge.Episodes >= 6 && r.Episodes >= r.Movies * 4) { return new PersonaInfo { Name = "The Binger", Blurb = "When you start a show, you finish it. Probably tonight." }; }
        if (r.Rewatches >= 5 && r.Rewatches * 4 >= r.Titles) { return new PersonaInfo { Name = "The Comfort Rewatcher", Blurb = "You know what you love, and you love watching it again." }; }
        if (r.Movies > r.Episodes) { return new PersonaInfo { Name = "The Cinephile", Blurb = "Movies over shows, every time. Lights down, phone away." }; }
        var g = r.TopGenres.FirstOrDefault()?.Name.ToLowerInvariant() ?? string.Empty;
        if (g.Contains("horror") || g.Contains("thriller")) { return new PersonaInfo { Name = "The Thrill Seeker", Blurb = "The scarier the better. You watched with the lights on, right?" }; }
        if (g.Contains("comedy")) { return new PersonaInfo { Name = "The Laugh Chaser", Blurb = "Comedy was your go-to. Good for you, good for your neighbours' ears." }; }
        if (g.Contains("animation") || g.Contains("family") || g.Contains("kids")) { return new PersonaInfo { Name = "The Kid at Heart", Blurb = "Cartoons and family nights. No shame, all joy." }; }
        if (g.Contains("documentary")) { return new PersonaInfo { Name = "The Curious One", Blurb = "You watched to learn something. Pub quizzes fear you." }; }
        if (g.Contains("action") || g.Contains("adventure")) { return new PersonaInfo { Name = "The Adrenaline Junkie", Blurb = "Explosions, car chases, heroes. You like it loud." }; }
        if (g.Contains("science") || g.Contains("fantasy")) { return new PersonaInfo { Name = "The Dreamer", Blurb = "Other worlds, other times. Reality can wait." }; }
        if (g.Contains("drama") || g.Contains("romance")) { return new PersonaInfo { Name = "The Feeler", Blurb = "Big stories, big feelings. Tissues within reach." }; }
        return new PersonaInfo { Name = "The All-Rounder", Blurb = "A bit of everything. You're impossible to pin down." };
    }

    // ---------------------------------------------------------------- crunching the whole server's year

    private sealed class YearData
    {
        public Dictionary<Guid, Person> People { get; } = new();
        public DateTime? EstimatedBefore { get; set; }
    }

    private async Task<YearData> GetYearAsync(int year)
    {
        lock (cache)
        {
            if (cache.TryGetValue(year, out var c) && DateTime.UtcNow - c.At < TimeSpan.FromMinutes(10)) { return c.Data; }
        }
        await gate.WaitAsync().ConfigureAwait(false);
        try
        {
            lock (cache)
            {
                if (cache.TryGetValue(year, out var c) && DateTime.UtcNow - c.At < TimeSpan.FromMinutes(10)) { return c.Data; }
            }
            var data = await Task.Run(() => Crunch(year)).ConfigureAwait(false);
            lock (cache) { cache[year] = (DateTime.UtcNow, data); }
            return data;
        }
        finally { gate.Release(); }
    }

    private YearData Crunch(int year)
    {
        var from = new DateTime(year, 1, 1);
        var to = from.AddYears(1);
        var data = new YearData();
        var (plays, historyStart) = LoadPlays(from, to);
        foreach (var play in plays)
        {
            if (!data.People.TryGetValue(play.UserId, out var p)) { data.People[play.UserId] = p = new Person(play.UserId); }
            if (play.ItemType is "TvChannel" or "Program") { p.LiveMinutes += play.Seconds / 60.0; continue; }
            if (play.ItemType is not ("Movie" or "Episode") || play.Seconds < 60) { continue; }
            var meta = Lookup(play.ItemId, play.ItemType, play.ItemName);
            var counted = play.Seconds >= Math.Min(300, (meta.RuntimeMinutes ?? 10) * 30);
            var screen = string.IsNullOrEmpty(play.Client) ? play.Device : play.Client;
            if (screen.StartsWith("Huefin for ", StringComparison.OrdinalIgnoreCase)) { screen = screen[11..]; }
            p.Add(play.Date, meta, play.Seconds / 60.0, counted, screen);
        }

        // Before the full history begins: each title's last-played date, counted once at its runtime.
        var cutoff = historyStart ?? DateTime.Now;
        if (cutoff > from)
        {
            var end = cutoff < to ? cutoff : to;
            var added = false;
            foreach (var uid in AllUserIds())
            {
                try
                {
                    var user = users.GetUserById(uid);
                    if (user == null) { continue; }
                    var items = library.GetItemList(new InternalItemsQuery(user) { IsPlayed = true, Recursive = true });
                    foreach (var item in items)
                    {
                        if (item is not (MediaBrowser.Controller.Entities.Movies.Movie or Episode)) { continue; }
                        var ud = userData.GetUserData(user, item);
                        if (ud?.LastPlayedDate is not DateTime lp) { continue; }
                        var when = lp.Kind == DateTimeKind.Utc ? lp.ToLocalTime() : lp;
                        if (when < from || when >= end) { continue; }
                        var meta = MetaOf(item);
                        if (!data.People.TryGetValue(user.Id, out var p)) { data.People[user.Id] = p = new Person(user.Id); }
                        p.Add(when, meta, meta.RuntimeMinutes ?? 30, true, null);
                        added = true;
                    }
                }
                catch (Exception e) { log.LogWarning(e, "Rewind: couldn't read last-played dates for a user"); }
            }
            if (added) { data.EstimatedBefore = end.Date; }
        }
        return data;
    }

    /// <summary>Plays in [from, to), and when the full history starts (null if there's none at all).</summary>
    private (List<Play> Plays, DateTime? Start) LoadPlays(DateTime from, DateTime to)
    {
        if (System.IO.File.Exists(PlaybackReportingDb))
        {
            try
            {
                var list = new List<Play>();
                DateTime? start = null;
                using var db = new SqliteConnection($"Data Source={PlaybackReportingDb};Mode=ReadOnly;Cache=Shared");
                db.Open();
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "SELECT MIN(DateCreated) FROM PlaybackActivity";
                    if (cmd.ExecuteScalar() is string s && DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d)) { start = d; }
                }
                using (var cmd = db.CreateCommand())
                {
                    cmd.CommandText = "SELECT DateCreated, UserId, ItemId, ItemType, ItemName, ClientName, DeviceName, PlayDuration FROM PlaybackActivity WHERE DateCreated >= $f AND DateCreated < $t";
                    cmd.Parameters.AddWithValue("$f", from.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture));
                    cmd.Parameters.AddWithValue("$t", to.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture));
                    using var rd = cmd.ExecuteReader();
                    while (rd.Read())
                    {
                        if (!DateTime.TryParse(Str(rd, 0), CultureInfo.InvariantCulture, DateTimeStyles.None, out var date)) { continue; }
                        if (!Guid.TryParse(Str(rd, 1), out var uid)) { continue; }
                        Guid.TryParse(Str(rd, 2), out var iid);
                        var secs = rd.IsDBNull(7) ? 0 : Convert.ToInt32(rd.GetValue(7), CultureInfo.InvariantCulture);
                        list.Add(new Play(date, uid, iid, Str(rd, 3), Str(rd, 4), Str(rd, 5), Str(rd, 6), secs));
                    }
                }
                if (start != null) { return (list, start); }
            }
            catch (Exception e) { log.LogWarning(e, "Rewind: couldn't read the Playback Reporting history; using Huefin's own log"); }
        }

        var own = new List<Play>();
        DateTime? first = null;
        try
        {
            if (System.IO.File.Exists(OwnLogPath))
            {
                foreach (var line in System.IO.File.ReadLines(OwnLogPath))
                {
                    Play? p;
                    try { p = JsonSerializer.Deserialize<Play>(line); }
                    catch (JsonException) { continue; }
                    if (p == null) { continue; }
                    first ??= p.Date;
                    if (p.Date >= from && p.Date < to) { own.Add(p); }
                }
            }
        }
        catch (IOException e) { log.LogWarning(e, "Rewind: couldn't read the play log"); }
        return (own, first);

        static string Str(SqliteDataReader rd, int i) => rd.IsDBNull(i) ? string.Empty : Convert.ToString(rd.GetValue(i), CultureInfo.InvariantCulture) ?? string.Empty;
    }

    internal sealed record Meta(string Key, string Id, string Name, bool IsEpisode, string? SeriesKey, string? SeriesId, string? SeriesName, string[] Genres, double? RuntimeMinutes);

    private Meta Lookup(Guid id, string type, string name)
    {
        Meta? m = null;
        lock (metaCache)
        {
            if (id != Guid.Empty && metaCache.TryGetValue(id, out m) && m != null) { return m; }
        }
        BaseItem? item = null;
        if (id != Guid.Empty)
        {
            try { item = library.GetItemById(id); }
            catch (Exception) { item = null; }
        }
        if (item is MediaBrowser.Controller.Entities.Movies.Movie or Episode) { m = MetaOf(item); }
        else if (type == "Episode")
        {
            // Gone from the library: Playback Reporting names episodes "Show - s01e02 - Title".
            var bits = name.Split(" - ", 2);
            var show = bits[0].Trim();
            m = new Meta(id.ToString("N"), id.ToString("N"), bits.Length > 1 ? bits[1].Trim() : name, true, "name:" + show.ToLowerInvariant(), null, show, Array.Empty<string>(), null);
        }
        else
        {
            m = new Meta("name:" + name.ToLowerInvariant(), id == Guid.Empty ? string.Empty : id.ToString("N"), name, false, null, null, null, Array.Empty<string>(), null);
        }
        lock (metaCache) { if (id != Guid.Empty) { metaCache[id] = m; } }
        return m;
    }

    private static Meta MetaOf(BaseItem item)
    {
        var runtime = item.RunTimeTicks is long t && t > 0 ? t / 600_000_000.0 : (double?)null;
        if (item is Episode e)
        {
            var sid = e.SeriesId == Guid.Empty ? null : e.SeriesId.ToString("N");
            var sname = string.IsNullOrEmpty(e.SeriesName) ? e.Name : e.SeriesName;
            return new Meta(e.Id.ToString("N"), e.Id.ToString("N"), e.Name ?? string.Empty, true, sid ?? "name:" + sname.ToLowerInvariant(), sid, sname, e.Genres ?? Array.Empty<string>(), runtime);
        }
        return new Meta(item.Id.ToString("N"), item.Id.ToString("N"), item.Name ?? string.Empty, false, null, null, null, item.Genres ?? Array.Empty<string>(), runtime);
    }

    // ---------------------------------------------------------------- one person's running totals

    internal sealed class Person
    {
        public Person(Guid id) => UserId = id;

        public Guid UserId { get; }
        public double Minutes { get; set; }
        public double LiveMinutes { get; set; }
        public double[] Months { get; } = new double[12];
        public Dictionary<string, int> Plays { get; } = new();
        public HashSet<string> Episodes { get; } = new();
        public Dictionary<string, ShowAgg> Shows { get; } = new();
        public Dictionary<string, MovieAgg> Movies { get; } = new();
        public Dictionary<string, int> Genres { get; } = new();
        public Dictionary<DateTime, (double Minutes, HashSet<string> Titles)> Days { get; } = new();
        public Dictionary<string, double> Devices { get; } = new();
        public Dictionary<(DateTime, string), HashSet<string>> ShowDays { get; } = new();
        public int LatePlays { get; set; }
        public int AllPlays { get; set; }
        public BingeAgg? Binge { get; set; }
        public Ref? First { get; set; }
        private DateTime firstDate = DateTime.MaxValue;
        private readonly HashSet<string> genreSeen = new();

        public void Add(DateTime when, Meta m, double minutes, bool counted, string? device)
        {
            Minutes += minutes;
            Months[when.Month - 1] += minutes;
            AllPlays++;
            if (when.Hour >= 22 || when.Hour < 4) { LatePlays++; }
            if (!string.IsNullOrWhiteSpace(device)) { Devices[device] = Devices.GetValueOrDefault(device) + minutes; }
            var day = when.Date;
            var dd = Days.TryGetValue(day, out var dv) ? dv : (0.0, new HashSet<string>());
            dd.Item1 += minutes;
            if (counted) { dd.Item2.Add(m.Key); }
            Days[day] = dd;
            if (!counted) { return; }

            Plays[m.Key] = Plays.GetValueOrDefault(m.Key) + 1;
            if (when < firstDate)
            {
                firstDate = when;
                First = new Ref { Id = m.IsEpisode ? (m.SeriesId ?? m.Id) : m.Id, Name = m.IsEpisode ? $"{m.SeriesName}: {m.Name}" : m.Name, Date = when.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) };
            }
            var genreKey = m.IsEpisode ? m.SeriesKey! : m.Key;
            if (genreSeen.Add(genreKey))
            {
                foreach (var g in m.Genres) { Genres[g] = Genres.GetValueOrDefault(g) + 1; }
            }
            if (m.IsEpisode)
            {
                Episodes.Add(m.Key);
                if (!Shows.TryGetValue(m.SeriesKey!, out var s)) { Shows[m.SeriesKey!] = s = new ShowAgg(m.SeriesKey!, m.SeriesId ?? string.Empty, m.SeriesName ?? m.Name); }
                s.Episodes.Add(m.Key);
                s.Minutes += minutes;
                var k = (day, m.SeriesKey!);
                if (!ShowDays.TryGetValue(k, out var eps)) { ShowDays[k] = eps = new HashSet<string>(); }
                eps.Add(m.Key);
                var n = eps.Count;   // different episodes that day, not replays
                if (Binge == null || n > Binge.Episodes) { Binge = new BingeAgg(s.Id, s.Name, n, day); }
            }
            else
            {
                if (!Movies.TryGetValue(m.Key, out var mv)) { Movies[m.Key] = mv = new MovieAgg(m.Key, m.Id, m.Name); }
                mv.Plays++;
                mv.Minutes += minutes;
            }
        }

        /// <summary>Shows and movies this person watched, for finding a watch twin.</summary>
        public Dictionary<string, (string Id, string Name, double Weight)> TitleKeys()
        {
            var d = new Dictionary<string, (string, string, double)>();
            foreach (var s in Shows.Values) { d[s.Key] = (s.Id, s.Name, s.Minutes); }
            foreach (var m in Movies.Values) { d[m.Key] = (m.Id, m.Name, m.Minutes); }
            return d;
        }
    }

    internal sealed class ShowAgg(string key, string id, string name)
    {
        public string Key { get; } = key;
        public string Id { get; } = id;
        public string Name { get; } = name;
        public HashSet<string> Episodes { get; } = new();
        public double Minutes { get; set; }
    }

    internal sealed class MovieAgg(string key, string id, string name)
    {
        public string Key { get; } = key;
        public string Id { get; } = id;
        public string Name { get; } = name;
        public int Plays { get; set; }
        public double Minutes { get; set; }
    }

    internal sealed record BingeAgg(string Id, string Name, int Episodes, DateTime Date);
}

// ---------------------------------------------------------------- what the apps receive (camelCase JSON)

public sealed class RewindResult
{
    public int Version { get; set; } = 1;
    public int Year { get; set; }
    public string? EstimatedBefore { get; set; }
    public int Minutes { get; set; }
    public int Titles { get; set; }
    public int Movies { get; set; }
    public int Episodes { get; set; }
    public int Shows { get; set; }
    public int Rewatches { get; set; }
    public int LiveMinutes { get; set; }
    public int[] Months { get; set; } = new int[12];
    public List<Top> TopShows { get; set; } = new();
    public List<Top> TopMovies { get; set; } = new();
    public List<GenreCount> TopGenres { get; set; } = new();
    public Day? BusiestDay { get; set; }
    public Binge? Binge { get; set; }
    public Ref? First { get; set; }
    public int LateNightPercent { get; set; }
    public string? FavoriteDevice { get; set; }
    public PersonaInfo Persona { get; set; } = new();
    public int? Percentile { get; set; }
    public bool Sharing { get; set; }
    public int Sharers { get; set; }
    public ServerStats Server { get; set; } = new();
    public Twin? Twin { get; set; }
    public List<Award> Awards { get; set; } = new();
}

public sealed class Top { public string Id { get; set; } = string.Empty; public string Name { get; set; } = string.Empty; public int Count { get; set; } public int Minutes { get; set; } }

public sealed class GenreCount { public string Name { get; set; } = string.Empty; public int Count { get; set; } }

public sealed class Day { public string Date { get; set; } = string.Empty; public int Minutes { get; set; } public int Titles { get; set; } }

public sealed class Binge { public string Id { get; set; } = string.Empty; public string Name { get; set; } = string.Empty; public int Episodes { get; set; } public string Date { get; set; } = string.Empty; }

public sealed class Ref { public string Id { get; set; } = string.Empty; public string Name { get; set; } = string.Empty; public string? Date { get; set; } }

public sealed class PersonaInfo { public string Name { get; set; } = string.Empty; public string Blurb { get; set; } = string.Empty; }

public sealed class ServerStats { public int People { get; set; } public int Hours { get; set; } public Ref? TopShow { get; set; } public Ref? TopMovie { get; set; } }

public sealed class Twin { public string Name { get; set; } = string.Empty; public int Shared { get; set; } public List<Ref> Titles { get; set; } = new(); }

public sealed class Award { public string Title { get; set; } = string.Empty; public string Name { get; set; } = string.Empty; public string Detail { get; set; } = string.Empty; public bool You { get; set; } }
