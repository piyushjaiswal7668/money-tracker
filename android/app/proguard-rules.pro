# ML Kit text recognition: only the Latin model is bundled; the other
# script packs are optional and intentionally absent.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# ML Kit loads parts of itself by reflection. Without these, release builds
# fail inside InputImage.fromFilePath with a NullPointerException, so reading
# screenshots and EPF passbooks on the phone breaks.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
