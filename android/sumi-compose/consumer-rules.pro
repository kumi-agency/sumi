# JNA and the generated UniFFI bindings are reached through reflection.
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
-keep class agency.kumi.sumi.ffi.** { *; }
-dontwarn java.awt.**
