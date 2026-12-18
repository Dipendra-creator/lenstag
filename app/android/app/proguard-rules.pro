# Only used if code shrinking is ever turned back on (see build.gradle.kts).
# Room creates each database's generated *_Impl class by reflection; keep its constructor.
# Losing it crashed v0.2.0 at launch inside WorkManager's startup provider.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }
-keep class androidx.room.RoomDatabase { *; }
