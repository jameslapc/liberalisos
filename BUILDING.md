# How to rebuild Liberalis V1.2.6 (and apply a later change)

A short guide for building and installing Liberalis updates. You do not need to be a programmer.
Copy each command exactly, press Enter, and wait until it finishes before
the next step. These steps do **not** build a new install USB; they only
rebuild the upgrade zip.

The finished file is always named `liberalis-v1.2.6-bundle.zip` and is
written in the folder *above* `liberalis-kickstart` (for example
`~/Downloads/liberalis-v1.2.6-bundle.zip` if you unzipped into Downloads).

---

## Rebuild the zip

1. Open **Konsole**.

2. Go to the folder where you saved the source zip (Downloads is typical):

   ```bash
   cd ~/Downloads
   ```

   If the file is somewhere else, change that path. Check with:

   ```bash
   ls liberalis-v1.2.6-bundle.zip
   ```

   You should see the file name printed back. If you already unzipped it
   earlier, skip to step 4 and `cd` into that `liberalis-kickstart` folder.

3. Unzip the source (a `liberalis-kickstart` folder appears):

   ```bash
   unzip -o liberalis-v1.2.6-bundle.zip
   ```

4. Enter that folder:

   ```bash
   cd liberalis-kickstart
   ```

5. Install the tools the build needs (safe to run even if some are
   already installed):

   ```bash
   sudo dnf install -y unzip zip python3 pykickstart rsync patch
   ```

   Type your password when asked. You will not see the letters as you type.

6. Rebuild the bundle (this runs checks and tests first; it can take a
   few minutes and does not change your installed system):

   ```bash
   ./build.sh
   ```

   When it works, the last line looks like:

   `Wrote /home/YOURNAME/Downloads/liberalis-v1.2.6-bundle.zip (... bytes)`

7. Confirm the new zip is in the folder above this one:

   ```bash
   ls -l ../liberalis-v1.2.6-bundle.zip
   ```

   That is the file to copy to another machine, if you need to.

---

## Upgrade this computer from what you just built

Stay in the `liberalis-kickstart` folder (if you are not there, run
`cd ~/Downloads/liberalis-kickstart`).

8. See what the upgrade would do (nothing is changed yet):

   ```bash
   sudo ./scripts/liberalis-upgrade-1.2.6.sh --dry-run
   ```

9. Apply it:

   ```bash
   sudo ./scripts/liberalis-upgrade-1.2.6.sh
   ```

10. Run it a second time. It should end with `Summary: 0 new, 0 updated`.

    ```bash
    sudo ./scripts/liberalis-upgrade-1.2.6.sh
    ```

Then close Liberalis Power if it is open, and open it again. More test
steps for the G14 are in `TESTING-V1.2.6.md`.

---

## Apply a future change (for example V1.2.6) and rebuild

Use this when you are given a later change file and asked to rebuild.
Work in the same `liberalis-kickstart` folder from step 4.

**If the file ends in `.zip`** (an overlay):

11. Unzip it on top of the current tree (`-o` overwrites older files):

    ```bash
    unzip -o ~/Downloads/NAME-OF-THE-CHANGE-FILE.zip -d ~/Downloads
    ```

    If the zip already contains a `liberalis-kickstart` folder, that
    command is enough. If it contains loose files, unzip it *inside*
    the tree instead:

    ```bash
    cd ~/Downloads/liberalis-kickstart
    unzip -o ~/Downloads/NAME-OF-THE-CHANGE-FILE.zip
    ```

**If the file ends in `.patch` or `.diff`:**

12. Apply the patch from inside `liberalis-kickstart`:

    ```bash
    cd ~/Downloads/liberalis-kickstart
    patch -p1 < ~/Downloads/NAME-OF-THE-CHANGE-FILE.patch
    ```

    It should say files were patched, with no `FAILED` lines.

13. Rebuild, then check the new zip (same as steps 6 and 7):

    ```bash
    cd ~/Downloads/liberalis-kickstart
    ./build.sh
    ls -l ../liberalis-v1.2.6-bundle.zip
    ```

    (The file name is `liberalis-v1.2.6-bundle.zip` from V1.2.6 on,
    until a later change tells you otherwise.)

14. Upgrade with the newest `scripts/liberalis-upgrade-1.2.X.sh` the
    change added (for V1.2.6: `liberalis-upgrade-1.2.6.sh`):

    ```bash
    sudo ./scripts/liberalis-upgrade-1.2.6.sh --dry-run
    sudo ./scripts/liberalis-upgrade-1.2.6.sh
    ```

    If a change adds no new upgrade script, use the newest one that is
    there (steps 8–10).

---

## If it says X, do Y

| If you see | Do this |
| --- | --- |
| `No such file or directory` or `unzip: cannot find` | You are in the wrong folder. Run `ls` and `cd` to the folder that actually has the zip, then try again. |
| `Permission denied` and `./build.sh` | Run `chmod +x ./build.sh` and then `./build.sh` again. |
| `command not found: ksflatten` or `ksvalidator` | Step 5 was skipped or failed. Run `sudo dnf install -y pykickstart` and retry `./build.sh`. |
| `command not found: zip` or `unzip` | Run `sudo dnf install -y zip unzip` and retry. |
| `command not found: patch` | Run `sudo dnf install -y patch` before applying a `.patch` file. |
| `Failed to download` or `Error: cache` from `dnf` | Check the network, then rerun the same `sudo dnf install -y …` command. |
| `V1.2 tests: FAILURES` or any `V1.2.x tests: FAILURES` | The zip was **not** written. Copy the whole terminal output and send it; do not use `--skip-tests` to force a zip. |
| `ksflatten FAILED` or `validate` failed | Same as above: send the terminal output. Usually a missing `pykickstart` package. |
| `Wrote …/liberalis-v1.2.6-bundle.zip` but you cannot find it | It is one folder above `liberalis-kickstart`. Run `ls -l ../liberalis-v1.2.6-bundle.zip` or look in `~/Downloads`. |
| `Run with sudo` (upgrade script) | Put `sudo` in front of the upgrade command (steps 8–9). |
| `This is a live session; install Liberalis first` | You are on the installer USB, not an installed system. Install Liberalis, boot from the disk, then run the upgrade. |
| `This does not look like Liberalis` | The upgrade is for an installed Liberalis system, not another distribution, unless you were told to use `--force`. |
| `patch: **** unexpected end of file` or `FAILED` | Do not finish the patch by hand. Send the error and the change file name. |
| `unknown option` from `./build.sh` | Use `./build.sh` with no extra words, unless you were told to use `--skip-tests`. |

This is not the live-ISO build. That one is different (`sudo ./scripts/build.sh` on a Liberalis machine or another machine with the 45 base) and is not covered here.
