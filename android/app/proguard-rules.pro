# R8 rules for the release build. Flutter and the Firebase plugins ship
# their own keep rules; these cover what they leave out.

# Flutter references Play Core (deferred components) without depending on it.
-dontwarn com.google.android.play.core.**

# Keep line numbers so crash reports stay readable, but hide source names.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile
