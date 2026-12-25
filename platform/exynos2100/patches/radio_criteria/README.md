The Exynos 2100 vendor exposes HIDL radio 1.5 on both slots. Its signal reporting call accepts one threshold and one serial. The framework patch lets the RIL allocate a separate serial for each threshold. AIDL keeps its usual batch dispatch.

### Detached metadata for a packaged JAR

APKTool finishes the JAR after UN1CA applies modules. To refresh its Android fs-verity sidecar in a full release build, run these commands from a configured build shell.

```bash
make_rom -x
bash platform/exynos2100/patches/radio_criteria/refresh_metadata.sh "$WORK_DIR/system/system/framework/telephony-common.jar"
make_rom -z
```

The helper requires the host `fsverity` program. It accepts the existing unsigned Android version 1 sidecar and regenerates its descriptor and Merkle tree from the final JAR. The flashable radio update already contains the regenerated sidecar.

The port retains Samsung's signed CompOS build manifest. Its telephony digest describes the stock S948B donor. The Exynos 2100 device does not advertise protected VM support. Android's CompOS client checks for that support before opening this manifest. The radio update preserves the existing verifier and the signed AVB hash trees on system and vendor.
