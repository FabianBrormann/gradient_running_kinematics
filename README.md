# GradientRunning pipeline

`GradientRunning_Pipeline.m` processes one participant’s treadmill running recordings at the six protocol inclines (1, 5, 10, 12.5, 15 and 17.5 %). It builds a Plug-in-Gait-oriented model and writes knee and hip angles, the shank–sole angle at foot strike (USW), shoulder–hip twist (SHV), and the step parameters.

Run the script in MATLAB. Three dialogs open in order:

1. Select the folder that contains this participant’s CSV files.
2. Connect that folder to a participant ID (P01–P10). The shoe and the running pace stored for that ID are used.
3. Select the folder in which the results should be saved. A subfolder with the participant ID is created inside it (`...\P09\`).

Cancelling a dialog stops the run. The group analysis is not started.

This is an own implementation oriented on Plug-in Gait. Numerical equality with Vicon Nexus has not been verified. Static zeroing, the knee cap at 180°, and the SHV definition are study-specific choices.

## Setup requirements

- MATLAB R2021a or newer.
- Signal Processing Toolbox (`butter`, `filtfilt`, `findpeaks`). The Statistics Toolbox is not required.
- `global_PDF.xlsx` next to the script, or in a `data` folder next to the script. The workbook supplies the running pace and, for trial names such as `JUM 02.csv`, the incline from the Interval Log.
- A static calibration trial. If the data folder has no calibration CSV, a file dialog asks for it. The individual zeros and the shoe-drop foot offset come from that trial.
- Vicon ASCII exports with a `Trajectories` block, marker coordinates in millimetres, and the 22 model markers listed below. Foot-strike and foot-off events (`Foot Strike`, `Foot Off`, context Left/Right) are required for gait cycles, USW, contact time and step length. Without them the angles are still written, and those event-based results stay empty.

Marker set: LASI, RASI, LPSI, RPSI, LTHI, RTHI, LKNE, RKNE, LTIB, RTIB, LANK, RANK, LHEE, RHEE, LTOE, RTOE, C7, T10, CLAV, STRN, LSHO, RSHO.

Dynamic trials are low-pass filtered with a zero-lag Butterworth filter (effective cut-off 6 Hz, 2nd order on each pass). The static trial is not filtered.

## Inputs

### Recordings in the selected folder

The file prefix does not have to match the participant ID chosen in the second dialog. A folder of `JUM *.csv` files can be connected to P09.

| File | Role |
| --- | --- |
| `*_Cal.csv`, or any CSV whose name contains `Cal` | Standing calibration trial. If none is found, a dialog asks for the file. |
| `*_Anthropometrie.csv` | Anthropometry, one parameter per line: `key;value;unit`. Lengths in cm or m are converted to mm. |
| `*_<incline>.csv` | Incline trial. A name ending in `_12` or `_17` is read as 12.5 % or 17.5 %. |
| `JUM 02.csv` and similar | Incline trial named like the Interval Log. `JUM 02` is matched to trial `JUM02` of the selected participant, and the gradient stored in that row is used. |

Rest recordings (`R1`, `R2`, …) are ignored. An incline that is not one of the six protocol grades is skipped.

### Anthropometry

If the folder contains an anthropometry CSV, that file is used. If it does not, known values are read from the Participants sheet of `global_PDF.xlsx` (knee width, ankle width, inter-ASIS, and a note such as `16mm` for the marker diameter). Anything still missing is requested in a dialog, in millimetres:

- marker diameter
- left and right leg length
- left and right knee width
- left and right ankle width
- left and right shoulder offset (zero is allowed)

Leg length must be between 400 and 1400 mm. Inter-ASIS distance, when it is not given, is measured from the static trial.

The shoe drop is not taken from the anthropometry file. It is the value stored for the selected ID:

| ID | Shoe | Drop |
| --- | --- | --- |
| P01 | On Cloudmonster 3 Hyper | 6 mm |
| P02 | Puma Deviate Pure NITRO | 8 mm |
| P03 | On Cloudboom Zone | 6 mm |
| P04 | Puma Deviate NITRO Elite 4 | 8 mm |
| P05 | New Balance FuelCell Rebel v5 | 6 mm |
| P06 | New Balance Fresh Foam X 880v15 | 6 mm |
| P07 | Nike Vomero Plus | 10 mm |
| P08 | New Balance 1080v15 | 6 mm |
| P09 | ASICS GEL-PURSUE 10 | 8 mm |
| P10 | New Balance Fresh Foam X 880v15 | 6 mm |

### Pace workbook

`global_PDF.xlsx`, Participants sheet: column A is the participant ID, column AG is the pace in min:s per km. A clock time such as 06:50 is read as 6 min 50 s. Treadmill speed is `1000 / pace` in m/s. Step length is that speed times the step time.

The Interval Log sheet links a trial name (`JUM02`) to the gradient that was actually run.

## Outputs

Results are written to `<chosen folder>/<ID>/`. For the examples below the ID is P09 and one trial label is `JUM02` (the Interval Log name) or `12` (an incline taken from the file name).

### Once per participant

| File | Contents |
| --- | --- |
| `P09_Calibration.mat` | Static reference: marker templates, foot-offset angles, and the individual zeros for knee, hip, ankle and SHV. |
| `P09_Calibration_QC.csv` | Knee, hip, ankle and SHV angle of every frame in the static window. |
| `P09_Summary.csv` | One row per incline: cadence (steps/min), step length (m), ground-contact time (ms), USW at foot strike (°) and its SD, SHV half-amplitude (°) and its SD, and the number of steps, contacts, strikes and cycles used. |
| `P09_GaitCycles.csv` | Knee and hip angle over the normalised cycle (0–100 %), left, right and the mean of both sides. 101 rows per incline. |
| `P09_USW_FootStrikes.csv` | USW at each foot strike, with the screening status (accepted, outlier, too few strikes, missing data). |
| `P09_Contacts.csv` | Each ground contact: side, start, end, contact time and status. |
| `P09_Steps.csv` | Each step: side, start, end, step time, step length and status. |
| `P09_SHV_Cycles.csv` | Each SHV cycle: frames, times and half-amplitude. |
| `P09_QC.csv` | One row per incline: invalid samples, clipped knee frames, reconstructed pelvis or thorax frames, pelvis-marker deviation above 10 mm, and USW outliers. |
| `P09_Results.mat` | All of the tables above, plus speed and the calibration, for later use. |
| `P09_Overview.png` and `.pdf` | Knee and hip over the gait cycle, knee–hip coordination, and USW at foot strike, one colour per incline. |

### Once per incline trial

| File | Contents |
| --- | --- |
| `P09_JUM02_TimeSeries.csv` | One row per frame: time, knee, hip, USW and SHV, whether the knee was capped at 180°, and whether a pelvis or thorax marker was reconstructed. |
| `P09_JUM02_JointCentres.csv` | Hip, knee, ankle and shoulder joint centres in millimetres (LHJC, RHJC, LKJC, RKJC, LAJC, RAJC, LSJC, RSJC). Written when `cfg.exportJointCentres` is true. |

Angle conventions in these files: the knee is the interior angle, with 180° as extension and hyperextension capped at 180°. Hip flexion and ankle dorsiflexion (USW) are positive. All four angles are expressed relative to the participant’s own static zero.

Figures are saved even when they are not shown on screen (`cfg.showPlots = false`). PNG files are 300 dpi; PDF files are vector graphics.
