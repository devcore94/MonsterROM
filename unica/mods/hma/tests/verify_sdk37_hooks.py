#!/usr/bin/env python3
"""Check HMA's SDK 37 hooks after applying the module to decoded jars."""

import argparse
from pathlib import Path


def method(source: str, signature: str) -> str:
    lines = source.splitlines()
    starts = [i for i, line in enumerate(lines)
              if line.startswith(".method ") and line.endswith(signature)]
    if len(starts) != 1:
        raise AssertionError(f"Expected one method {signature}, found {len(starts)}")
    start = starts[0]
    end = next((i for i in range(start + 1, len(lines))
                if lines[i] == ".end method"), None)
    if end is None:
        raise AssertionError(f"Unterminated method {signature}")
    return "\n".join(lines[start:end + 1])


def check_once(source: str, method_source: str, hook: str) -> None:
    if source.count(hook) != 1 or method_source.count(hook) != 1:
        raise AssertionError(f"Hook missing, duplicated, or in the wrong method: {hook}")


def verify(framework: Path, services: Path) -> None:
    pm = (services / "smali_classes2/com/android/server/pm")
    filter_source = (pm / "AppsFilterBase.smali").read_text()
    filter_method = method(filter_source, "shouldFilterApplication(Lcom/android/server/pm/snapshot/PackageDataSnapshot;ILjava/lang/Object;Lcom/android/server/pm/pkg/PackageStateInternal;I)Z")
    filter_hook = "invoke-static/range {p2 .. p5}, Lcom/android/server/pm/PersonalAppVisibility;->shouldFilter(ILjava/lang/Object;Lcom/android/server/pm/pkg/PackageStateInternal;I)Z"
    check_once(filter_source, filter_method, filter_hook)
    if not (filter_method.index(":cond_4\n") < filter_method.index(filter_hook)
            < filter_method.index("mCacheReady:Z")):
        raise AssertionError("Visibility hook is outside the pre-cache decision")

    pms_source = (pm / "PackageManagerService.smali").read_text()
    pms_method = method(pms_source, "systemReady()V")
    start_hook = "invoke-static {v0, v1}, Lcom/android/server/pm/PersonalAppVisibility;->start(Landroid/content/Context;Landroid/os/Handler;)V"
    check_once(pms_source, pms_method, start_hook)
    expected = (
        "iget-object v0, p0, Lcom/android/server/pm/PackageManagerService;->mContext:Landroid/content/Context;\n\n"
        "    iget-object v1, p0, Lcom/android/server/pm/PackageManagerService;->mBackgroundHandler:Landroid/os/Handler;\n\n"
        "    " + start_hook
    )
    if expected not in pms_method or pms_method.index("Lcom/samsung/android/server/pm/lifecycle/PmLifecycleImpl;->onSystemReady()V") > pms_method.index(start_hook):
        raise AssertionError("HMA startup arguments or system-ready ordering changed")

    visibility_source = (services / "smali_classes3/com/android/server/pm/PersonalAppVisibility.smali").read_text()
    method(visibility_source, "shouldFilter(ILjava/lang/Object;Lcom/android/server/pm/pkg/PackageStateInternal;I)Z")
    method(visibility_source, "start(Landroid/content/Context;Landroid/os/Handler;)V")
    choices_source = (framework / "smali_classes7/io/mesalabs/unica/HideAppListUtils.smali").read_text()
    for signature in (
        "getManagementApps(Landroid/content/Context;I)Ljava/util/Set;",
        "getPackages(Landroid/content/ContentResolver;I)Ljava/util/Set;",
        "isEnabled(Landroid/content/ContentResolver;I)Z",
        "setEnabled(Landroid/content/Context;Z)Z",
        "setSelected(Landroid/content/Context;Ljava/lang/String;Z)Z",
    ):
        method(choices_source, signature)
    print("HMA hooks are in the SDK 37 package-query and system-ready methods; helper signatures match.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--framework-smali-root", type=Path, required=True)
    parser.add_argument("--services-smali-root", type=Path, required=True)
    args = parser.parse_args()
    verify(args.framework_smali_root, args.services_smali_root)


if __name__ == "__main__":
    main()
