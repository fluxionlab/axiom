diff --git a/src/computations/moon.pkg b/src/computations/moon.pkg
index 30a4403..0c1331b 100644
--- a/src/computations/moon.pkg
+++ b/src/computations/moon.pkg
@@ -3,12 +3,12 @@ import {
   "fluxionlab/axiom/driver",
   "fluxionlab/axiom/storage",
   "fluxionlab/axiom/runtime",
+  "fluxionlab/axiom/internal/kernel",
   "moonbitlang/core/json",
 }
 
 import {
   "moonbitlang/core/async",
-  "fluxionlab/axiom/internal/kernel",
 } for "test"
 
 supported_targets = "native+js"
diff --git a/src/driver/moon.pkg b/src/driver/moon.pkg
index 4c6431e..d69524e 100644
--- a/src/driver/moon.pkg
+++ b/src/driver/moon.pkg
@@ -2,6 +2,7 @@ import {
   "fluxionlab/axiom/core",
   "moonbitlang/core/async",
   "moonbitlang/core/encoding/utf8",
+  "fluxionlab/axiom/internal/kernel",
 }
 
 #cfg(target="native")
diff --git a/src/moon.pkg b/src/moon.pkg
index da5220b..d0f117e 100644
--- a/src/moon.pkg
+++ b/src/moon.pkg
@@ -1,6 +1,7 @@
 // Root package of fluxionlab/axiom — unified facade over all 7 active subpackages.
 
 import {
+  "fluxionlab/axiom/internal/kernel",
   "fluxionlab/axiom/core",
   "fluxionlab/axiom/driver",
   "fluxionlab/axiom/storage",
@@ -19,7 +20,6 @@ import {
   "fluxionlab/axiom/storage",
   "fluxionlab/axiom/runtime",
   "fluxionlab/axiom/computations",
-  "fluxionlab/axiom/internal/kernel",
 } for "test"
 
 supported_targets = "native+js"
## README vs e225a67
314c314
<   let assets = ctrl.storage.find(db, "Asset")
---
>   let assets = ctrl.find_records("Asset")
322c322
<   let entries = ctrl.storage.find(db, "CatalogEntry")
---
>   let entries = ctrl.find_records("CatalogEntry")
