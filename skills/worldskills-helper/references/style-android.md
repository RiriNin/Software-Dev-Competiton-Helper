# Style: Android Jetpack Compose + Navigation Compose (NavHost)

Derived from the user's MobileCambodia / MobileIndonesia projects, with NavHost navigation
(the user's chosen navigation style) instead of one Activity per screen.

## Project shape

```
<Name>/
  settings.gradle.kts, build.gradle.kts, gradle/libs.versions.toml, gradle/wrapper/*
  app/build.gradle.kts
  app/src/main/AndroidManifest.xml        INTERNET permission + usesCleartextTraffic="true"
  app/src/main/java/com/example/<pkg>/
    MainActivity.kt      setContent { Theme { App() } }, NavHost with all routes
    Nin.kt               BaseUrl, JSON helpers, date format helpers, Summon(image)
    <Feature>Screen.kt   one @Composable per screen: fun LoginScreen(nav: NavController)
    ui/theme/*           generated theme
  app/src/main/res/drawable/   TP images (lowercase, a-z0-9_)
```

## Dependencies (offline-cached only)

```kotlin
implementation("androidx.compose.material:material-icons-extended")
implementation("androidx.navigation:navigation-compose:2.9.0")   // cached: 2.7.7, 2.8.0, 2.9.0
// + the template defaults (compose BOM, material3, activity-compose, core-ktx, lifecycle)
```
No Retrofit, OkHttp, Gson, Coil, Room, Hilt. Networking = `URL.readText()` / `HttpURLConnection` + `org.json`.

## MainActivity with NavHost

```kotlin
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MobileXTheme {
                val nav = rememberNavController()
                NavHost(nav, startDestination = "home") {
                    composable("home") { HomeScreen(nav) }
                    composable("register") { RegisterScreen(nav) }
                    composable("detail/{id}") { DetailScreen(nav, it.arguments?.getString("id")?.toInt() ?: 0) }
                }
            }
        }
    }
}
```

- Navigate: `nav.navigate("detail/${item.getInt("id")}")`; back: `nav.popBackStack()`.
- Logout / go home clearing stack: `nav.navigate("home") { popUpTo(0) }`.
- Bottom tabs when the TP shows them: `Scaffold(bottomBar = { NavigationBar { NavigationBarItem(selected, onClick = { nav.navigate(route) }, icon = { Icon(Icons.Default.Home, "") }, label = { Text("Home") }) } })`.
- Icons: `Icons.Default.X` / `Icons.AutoMirrored.Filled.ArrowBack` from material-icons-extended.

## Screen pattern (user style)

```kotlin
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ListScreen(nav: NavController) {
    val c = LocalContext.current
    var items by remember { mutableStateOf(emptyList<JSONObject>()) }

    LaunchedEffect(Unit) {
        CoroutineScope(Dispatchers.IO).launch {
            items = JSONArray(URL("$BaseUrl/items").readText()).gather()
        }
    }

    Scaffold(
        modifier = Modifier.fillMaxSize(),
        topBar = { TopAppBar({ Text("Items") }, navigationIcon = { IconButton({ nav.popBackStack() }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "") } }) }
    ) { innerPadding ->
        LazyColumn(
            modifier = Modifier.padding(innerPadding).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            items(items) {
                Card(modifier = Modifier.fillMaxWidth().clickable { nav.navigate("detail/${it.getInt("id")}") }) {
                    Text(it.getString("name"), modifier = Modifier.padding(10.dp))
                }
            }
        }
    }
}
```

- Short variable names (`c` for context, `it`), `Column`/`Row` with `Arrangement.spacedBy`, `Spacer(Modifier.height(..))`.
- State: `var x by remember { mutableStateOf(...) }`; persisted settings via
  `c.getSharedPreferences("config", Context.MODE_PRIVATE)`.
- Messages: `Toast.makeText(c, "Saved", Toast.LENGTH_SHORT).show()` (switch to Main: `withContext(Dispatchers.Main)`).
- Dropdown: `ExposedDropdownMenuBox` or `DropdownMenu` + `DropdownMenuItem` (user used DropdownMenu in a TopAppBar).
- Dialogs: `Dialog(onDismissRequest) { Card { ... } }` / `AlertDialog`.

## POST / PUT with org.json

```kotlin
fun send(method: String, url: String, body: JSONObject): Pair<Int, String> {
    val con = URL(url).openConnection() as HttpURLConnection
    con.requestMethod = method
    con.setRequestProperty("Content-Type", "application/json")
    con.doOutput = true
    con.outputStream.use { it.write(body.toString().toByteArray()) }
    val code = con.responseCode
    val text = (if (code < 400) con.inputStream else con.errorStream)?.bufferedReader()?.readText() ?: ""
    return code to text
}
```

## Nin.kt helpers (user's)

```kotlin
const val BaseUrl = "http://10.0.2.2:5101/api"   // emulator -> PC localhost

fun JSONArray.gather(): List<JSONObject> = (0 until length()).map { getJSONObject(it) }

@Composable
fun Context.Summon(name: String): ImageBitmap {
    val id = resources.getIdentifier(name.substringBeforeLast("."), "drawable", packageName)
    return ImageBitmap.imageResource(id)
}
```

Date formatting helpers use `DateTimeFormatter.ofPattern(pattern)` with `@RequiresApi(Build.VERSION_CODES.O)`
(minSdk 24) - or set minSdk 26 to drop the annotations.

## Build / run

- `Build-Project.ps1 -Path <android project dir>` runs `gradlew assembleDebug --offline` and prints errors only.
- Run: Android Studio Run button (click tier OK). Emulator window is full tier for testing.
