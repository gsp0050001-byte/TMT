package com.tmtcio.app

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.util.Size
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private val photoRequest = 7138

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tmtcio.app/profile")
            .setMethodCallHandler { call, result ->
                if (call.method != "pickPhoto") result.notImplemented()
                else if (pending != null) result.error("busy", "Picker already open", null)
                else {
                    pending = result
                    try {
                        val picker = if (Build.VERSION.SDK_INT >= 33)
                            Intent(android.provider.MediaStore.ACTION_PICK_IMAGES)
                        else Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        startActivityForResult(picker.setType("image/*"), photoRequest)
                    } catch (_: Exception) {
                        pending = null
                        result.error("picker", "Gallery unavailable", null)
                    }
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != photoRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val reply = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) return reply.success(null)
        Thread {
            try {
                require(uri.scheme == "content")
                val photo = if (Build.VERSION.SDK_INT >= 29)
                    contentResolver.loadThumbnail(uri, Size(384, 384), null)
                else legacyThumbnail(uri)
                val side = minOf(photo.width, photo.height)
                val square = Bitmap.createBitmap(photo, (photo.width-side)/2, (photo.height-side)/2, side, side)
                val bytes = ByteArrayOutputStream()
                check(Bitmap.createScaledBitmap(square, 256, 256, true)
                    .compress(Bitmap.CompressFormat.JPEG, 88, bytes))
                runOnUiThread { reply.success(bytes.toByteArray()) }
            } catch (_: Exception) {
                runOnUiThread { reply.error("photo", "Cannot read image", null) }
            }
        }.start()
    }

    private fun legacyThumbnail(uri: Uri): Bitmap {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, opts) }
        require(opts.outWidth > 0 && opts.outHeight > 0)
        opts.inJustDecodeBounds = false
        while (maxOf(opts.outWidth, opts.outHeight) / opts.inSampleSize > 768) opts.inSampleSize *= 2
        val image = contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, opts) }!!
        val orientation = contentResolver.openInputStream(uri)!!.use {
            android.media.ExifInterface(it).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)
        }
        val rotation = when (orientation) { 3,4 -> 180f; 5,6 -> 90f; 7,8 -> 270f; else -> 0f }
        val matrix = android.graphics.Matrix().apply {
            setRotate(rotation)
            if (orientation in listOf(2,4,5,7)) postScale(-1f, 1f)
        }
        return Bitmap.createBitmap(image, 0, 0, image.width, image.height, matrix, true)
    }
}
