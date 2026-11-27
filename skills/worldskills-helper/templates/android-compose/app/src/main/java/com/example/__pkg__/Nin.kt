package com.example.__pkg__

import android.content.Context
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.res.imageResource
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter

// Emulator -> PC localhost is 10.0.2.2. Real phone -> PC LAN IP.
const val BaseUrl = "http://10.0.2.2:5000/api"

fun JSONArray.gather(): List<JSONObject> =
    (0 until length()).map { getJSONObject(it) }

// POST/PUT/DELETE with a JSON body. Returns (status code, response text). Call from Dispatchers.IO.
fun send(method: String, url: String, body: JSONObject? = null): Pair<Int, String> {
    val con = URL(url).openConnection() as HttpURLConnection
    con.requestMethod = method
    con.setRequestProperty("Content-Type", "application/json")
    if (body != null) {
        con.doOutput = true
        con.outputStream.use { it.write(body.toString().toByteArray()) }
    }
    val code = con.responseCode
    val text = (if (code < 400) con.inputStream else con.errorStream)?.bufferedReader()?.readText() ?: ""
    return code to text
}

@RequiresApi(Build.VERSION_CODES.O)
fun LocalDateTime.format(pattern: String) =
    format(DateTimeFormatter.ofPattern(pattern))

@RequiresApi(Build.VERSION_CODES.O)
fun LocalDate.format(pattern: String) =
    format(DateTimeFormatter.ofPattern(pattern))

@RequiresApi(Build.VERSION_CODES.O)
fun LocalTime.format(pattern: String) =
    format(DateTimeFormatter.ofPattern(pattern))

// Image from res/drawable by file name ("map1.png" -> R.drawable.map1)
@Composable
fun Context.Summon(name: String): ImageBitmap {
    val id = resources.getIdentifier(name.substringBeforeLast(".").lowercase(), "drawable", packageName)
    return ImageBitmap.imageResource(id)
}
