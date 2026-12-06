using System.Reflection;
foreach (var f in Directory.GetFiles(AppContext.BaseDirectory, "*.dll")) {
  var n = Path.GetFileName(f); if (!(n.StartsWith("Kokoro") || n.StartsWith("Misaki"))) continue;
  Console.WriteLine("=== " + n);
  try { foreach (var t in Assembly.LoadFrom(f).GetExportedTypes()) {
    Console.WriteLine("TYPE " + t.FullName + (t.IsEnum ? " enum: " + string.Join(",", Enum.GetNames(t)) : ""));
    foreach (var m in t.GetMembers(BindingFlags.Public|BindingFlags.Instance|BindingFlags.Static|BindingFlags.DeclaredOnly))
      Console.WriteLine("   " + m.MemberType + " " + m);
  } } catch (Exception e) { Console.WriteLine(e.Message); }
}
