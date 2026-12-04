# AdMob (google_mobile_ads) donosi WorkManager. R8 je uklonio konstruktor Room baze
# WorkDatabase_Impl, pa je aplikacija padala odmah pri pokretanju (build 2157):
# "Failed to create an instance of androidx.work.impl.WorkDatabase".
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
