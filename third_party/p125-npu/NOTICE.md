# Snapshot scope

This repository is a research snapshot of the P125 NPU project. The ARCH67 nominal simulation inputs are now included under `sim/deps/` and listed in `sim/deps/MANIFEST.json` so an authorized teammate can run the same workload after installing the tools. The repository still does not include the vendor PDS installation, proprietary board files, WSL caches, or generated synthesis databases.

No license is granted for the surrounding vendor or upstream dependencies. The files in `sim/deps/parent_selected/` and `sim/deps/workload/` are frozen research inputs copied from the local P02/P124/P77 environment; keep this repository private and redistribute them only where you have authorization. Add a project license only after deciding how the RTL and third-party components may be redistributed.
