%% =======================================================================
%  GradientRunning_Pipeline.m
%  Running kinematics on the treadmill at six inclines (1 – 17.5 %)
%  -----------------------------------------------------------------------
%  Project : #gradientrunning – Institut für Sportwissenschaft,
%            Universitaet Tuebingen (Biomechanik)
%  Authors : T.K. (original code) & Fabian Brormann (supervisor, modified)
%  Version : 3.0 (2026-12) – single-file version of the former scripts
%            Butterworth_Batch, Build_JointCenterData, KW_HW_JointCenterData,
%            USW, SHV_JointCenterData, Laufparameter and the five group scripts
%
%  STAND-ALONE USE
%   1  A dialog asks for the folder that holds one participant's CSV files
%      (static calibration, anthropometry and the incline trials).
%   2  A second dialog connects that folder to a participant ID (P01–P10).
%      The shoe drop and the running pace stored for that ID are applied.
%   3  A third dialog asks where the results should be saved. They are
%      written to a subfolder named after the chosen ID.
%   The group analysis (Stage B) is not started.
%
%  PIPELINE
%   Stage A – the chosen participant
%     A1  Read Vicon ASCII exports (static calibration + incline trials)
%     A2  Static calibration: marker templates, foot offset (shoe drop),
%         individual zero for knee, hip, ankle (USW) and SHV
%     A3  Per incline trial:
%           - zero-lag Butterworth low-pass of the marker trajectories
%           - Plug-in-Gait-oriented model: joint centres + segment frames
%           - knee / hip angle, normalised gait cycle (0–100 %)
%           - USW at foot strike (with robust outlier screening)
%           - SHV half amplitude
%           - cadence, step length, ground contact time
%   Stage B – group (functions kept, not started by this standalone run)
%     B1  One value per participant and incline (participants weighted
%         equally): descriptive statistics, change vs. baseline incline,
%         complete-case statistics, box plots and mean ± SD plots
%     B2  Group-mean gait-cycle curves (knee, hip) and knee–hip coordination
%
%  DATA FOLDER (chosen in the first dialog; the file prefix may differ
%  from the participant ID selected in the second dialog)
%   <data>/*_Cal.csv              static calibration trial, or a CSV whose
%                                 name contains "Cal"; otherwise a file dialog
%   <data>/*_Anthropometrie.csv   anthropometry (key;value;unit). If it is
%                                 absent, values are read from global_PDF.xlsx
%                                 and any Plug-in Gait length still missing
%                                 is requested in a dialog
%   <data>/*_<incline>.csv        incline trials (a name ending in _12 = 12.5 %)
%   Trial names such as "NN_99.csv" are matched to the Interval Log of
%   global_PDF.xlsx (JUM02 -> the gradient recorded for that participant).
%   global_PDF.xlsx               running pace and the interval log, next to
%                                 this script or in a data folder beside it
%   <output>/<id>/...             Stage A output
%
%  REQUIREMENTS
%   MATLAB R2021a or newer, Signal Processing Toolbox (butter, filtfilt,
%   findpeaks). No Statistics Toolbox needed.
%
%  ABBREVIATIONS
%   KW  / HW  knee angle / hip angle (Knie-, Hüftwinkel)
%   USW       shank–sole angle at foot strike (Unterschenkel-Sohlen-Winkel)
%   SHV       shoulder–hip axis twist (Schulter-Hüft-Verwringung)
%   HJC, KJC, AJC, SJC  hip, knee, ankle, shoulder joint centre
%
%  REFERENCES
%   Davis RB, Õunpuu S, Tyburski D, Gage JR (1991). A gait analysis data
%     collection and reduction technique. Hum Mov Sci 10, 575–587.
%   Vicon Motion Systems. Plug-in Gait Reference Guide (Nexus 2.16).
%   Winter DA (2009). Biomechanics and Motor Control of Human Movement,
%     4th ed. Wiley – cut-off correction for multiple filter passes.
%   Iglewicz B, Hoaglin DC (1993). How to Detect and Handle Outliers.
%     ASQC – modified z-score.
%
%  NOTE  Own implementation oriented on Plug-in Gait. Numerical equality
%        with Vicon Nexus has not been verified. Static zeroing, the knee
%        cap at 180° and the SHV definition are study-specific choices.
%  =======================================================================

clear; clc;

%% 1  SETTINGS ============================================================

% --- Cohort offered in the participant dialog ---------------------------
cfg.participants    = compose("P%02d", 1:10);  % participant IDs
cfg.inclines        = [1 5 10 12.5 15 17.5];   % treadmill incline [%]
cfg.baseline        = 1;                       % reference incline for change scores

% --- Output ---------------------------------------------------------------
cfg.exportJointCentres = true;                 % joint-centre CSV per trial
cfg.showPlots          = false;                % figures are always saved
cfg.figureFormats      = ["png" "pdf"];

% --- Marker filter (dynamic trials only; the static trial stays raw) -----
cfg.cutoffHz    = 6;      % effective -3 dB cut-off of the two-pass filter [Hz]
cfg.filterOrder = 2;      % order per pass -> 4th order zero-lag (filtfilt)

% --- Static calibration -----------------------------------------------------
cfg.calibrationFrames = [];   % [] = calmest complete 2-s window, or [first last]

% --- USW foot-strike screening (per trial and side) -----------------------
cfg.usw.excludeOutliers  = true;
cfg.usw.modifiedZ        = 3.5;   % modified z-score limit
cfg.usw.minDeviation_deg = 4;     % lower bound of the outlier limit [deg]
cfg.usw.minForCheck      = 5;     % fewer valid strikes -> no outlier check
cfg.usw.minPerSide       = 3;     % fewer accepted strikes -> side dropped

% --- SHV cycle detection --------------------------------------------------
cfg.shv.minPeakDistance_s = 0.40; % minimum time between two maxima [s]
cfg.shv.minProminence_deg = 2;    % minimum peak prominence [deg]

% --- Treadmill speed from the running pace in Excel (min:s per km) --------
cfg.pace.file          = "global_PDF.xlsx";
cfg.pace.sheet         = 1;
cfg.pace.range         = "A6:AG1000";  % column A = participant ID
cfg.pace.column        = 33;           % column AG = pace
cfg.pace.numericFormat = "hh:mm";      % "hh:mm" if 6:50 was stored as 06:50,
                                       % "mm:ss" if stored as 00:06:50

% --- Shoe drop = heel minus forefoot sole thickness [mm] -----------------
% Manufacturer data; replaces the SoleDelta entries of the anthropometry file.
cfg.shoes = table( ...
    compose("P%02d", (1:10)'), ...
    [6 8 6 8 6 6 10 6 8 6]', ...
    ["On Cloudmonster 3 Hyper"; "Puma Deviate Pure NITRO"; "On Cloudboom Zone"; ...
     "Puma Deviate NITRO Elite 4"; "New Balance FuelCell Rebel v5"; ...
     "New Balance Fresh Foam X 880v15"; "Nike Vomero Plus"; ...
     "New Balance 1080v15"; "ASICS GEL-PURSUE 10"; "New Balance Fresh Foam X 880v15"], ...
    'VariableNames', {'Participant', 'Drop_mm', 'Shoe'});

% --- Group statistics -----------------------------------------------------
cfg.completeCasesOnly = false;   % true: only participants valid at all inclines

%% 2  RUN =================================================================

scriptDir = fileparts(mfilename('fullpath'));
cfg.paceFile = resolvePaceFile(scriptDir, cfg);

startDir = fullfile(scriptDir, "data");
if ~isfolder(startDir), startDir = scriptDir; end

% 1 — where the recordings are
dataDir = uigetdir(startDir, "Select the folder with this participant's CSV files");
if isequal(dataDir, 0)
    fprintf('Cancelled: no data folder selected.\n');
    return;
end
csvFiles = dir(fullfile(dataDir, '*.csv'));
csvFiles = csvFiles(~[csvFiles.isdir]);
assert(~isempty(csvFiles), 'No CSV files in %s.', dataDir);

% 2 — which hardcoded participant (shoe, pace) these files belong to
id = chooseParticipant(dataDir, cfg);
if id == ""
    fprintf('Cancelled: no participant selected.\n');
    return;
end

% 3 — where the results go (<chosen folder>/<id>/)
saveDir = uigetdir(scriptDir, "Select where to save the results (a " + id + " folder is created inside)");
if isequal(saveDir, 0)
    fprintf('Cancelled: no output folder selected.\n');
    return;
end

fprintf('\nData folder : %s\nParticipant : %s\nOutput      : %s\n', ...
    dataDir, id, fullfile(saveDir, id));
processParticipant(id, dataDir, saveDir, cfg);
fprintf('\nDone. Results: %s\n', fullfile(saveDir, id));


%% =======================================================================
%  STAGE A – PARTICIPANT
%  =======================================================================

function processParticipant(id, dataDir, outRoot, cfg)
% Complete Stage A for one participant; writes all files to <output>/<id>.
fprintf('\n===== %s =====\n', id);
assert(isfolder(dataDir), 'Data folder missing: %s', dataDir);
out = fullfile(outRoot, id);
if ~isfolder(out), mkdir(out); end

% --- A1/A2  Static calibration --------------------------------------------
A     = loadAnthropometry(dataDir, id, cfg);
Dstat = readViconCSV(resolveCalibration(dataDir, id));
A     = completeAnthropometry(A, Dstat, id, cfg);
C     = staticCalibration(Dstat, A, cfg);
save(fullfile(out, id + "_Calibration.mat"), 'C', '-v7');
writetable(C.qc, fullfile(out, id + "_Calibration_QC.csv"));
fprintf('Static window frames %g–%g | knee flexion L/R %.1f/%.1f° | SHV ref %.1f°\n', ...
    C.frames(1), C.frames(end), C.kneeFlexion_deg, C.SHV_deg);

% --- A3  Incline trials ------------------------------------------------------
speed  = readTreadmillSpeed(id, cfg);
trials = listTrials(dataDir, id, cfg);
nT = height(trials);
parts = struct('summary', {cell(nT,1)}, 'cycles', {cell(nT,1)}, ...
    'footStrikes', {cell(nT,1)}, 'contacts', {cell(nT,1)}, ...
    'steps', {cell(nT,1)}, 'shvCycles', {cell(nT,1)}, 'qc', {cell(nT,1)});

for t = 1:nT
    label = id + "_" + trials.Label(t);
    T = analyseTrial(trials.File(t), trials.Incline(t), label, A, C, speed, cfg);
    writetable(T.timeSeries, fullfile(out, label + "_TimeSeries.csv"));
    if cfg.exportJointCentres
        writetable(T.centres, fullfile(out, label + "_JointCentres.csv"));
    end
    for f = fieldnames(parts)'
        parts.(f{1}){t} = T.(f{1});
    end
    s = T.summary;
    fprintf('%-8s %5.1f %% | cadence %.1f/min | contact %.0f ms | USW %.1f° | SHV %.1f° | knee cycles L/R %d/%d\n', ...
        label, s.Incline_percent, s.Cadence_steps_min, s.ContactTime_ms, ...
        s.USW_deg, s.SHV_HalfAmplitude_deg, s.N_KneeCycles_L, s.N_KneeCycles_R);
end

% --- Collect, save, plot --------------------------------------------------
R = struct('participant', id, 'speed_m_s', speed, 'calibration', C);
for f = fieldnames(parts)'
    R.(f{1}) = vertcat(parts.(f{1}){:});
end
writetable(R.summary,     fullfile(out, id + "_Summary.csv"));
writetable(R.cycles,      fullfile(out, id + "_GaitCycles.csv"));
writetable(R.footStrikes, fullfile(out, id + "_USW_FootStrikes.csv"));
writetable(R.contacts,    fullfile(out, id + "_Contacts.csv"));
writetable(R.steps,       fullfile(out, id + "_Steps.csv"));
writetable(R.shvCycles,   fullfile(out, id + "_SHV_Cycles.csv"));
writetable(R.qc,          fullfile(out, id + "_QC.csv"));
save(fullfile(out, id + "_Results.mat"), 'R', '-v7');
plotParticipantOverview(R, out, cfg);
end


function T = analyseTrial(file, incline, label, A, C, speed, cfg)
% All per-trial computations; returns tables for export and the group stage.
[D, E] = readViconCSV(file);
if ~isempty(D.missingMarkers)
    warning('%s: missing markers %s.', label, strjoin(D.missingMarkers, ', '));
end
D = filterMarkers(D, cfg);
J = buildModel(D, A, C, false);
Q = segmentAngles(J);
t = D.time;                                   % (frame-1)/fs, same base as events

% Static zero and angle conventions
kneeFlex = wrap180(Q.knee - C.kneeFlexion_deg);
knee     = 180 - kneeFlex;                    % interior angle, 180° = extension
clipped  = knee > 180;
knee(clipped) = 180;                          % hyperextension capped at 180°
hip = wrap180(Q.hip   - C.hipFlexion_deg);          % flexion positive
usw = wrap180(Q.ankle - C.ankleDorsiflexion_deg);   % dorsiflexion positive
shv = wrap180(Q.shv   - C.SHV_deg);                 % NaN without thorax reference

if isempty(E.LeftStrike) && isempty(E.RightStrike)
    warning('%s: no foot-strike events – no cycles, USW or step parameters.', label);
end

% Event-based analyses
K = normaliseCycles(t, knee, E, D.fs);
H = normaliseCycles(t, hip,  E, D.fs);
S = screenStrikes(sampleAtStrikes(t, usw, E, D.fs), cfg.usw, label);
[G, St] = gaitParameters(E, t(1), t(end), speed);
[amp, c0, c1] = shvCycles(shv, D.frame, ...
    max(1, round(cfg.shv.minPeakDistance_s*D.fs)), cfg.shv.minProminence_deg);

% Summary: one row per trial (= incline)
okStep = St.Status == "Valid" & St.StepTime_s > 0;
okCon  = G.Status  == "Valid" & G.ContactTime_ms > 0;
okUSW  = S.Accepted;
s.Incline_percent       = incline;
s.Cadence_steps_min     = 60*sum(okStep) / sum(St.StepTime_s(okStep));  % 60·N / Σ step time
s.StepLength_m          = meanOf(St.StepLength_m(okStep));
s.N_Steps               = sum(okStep);
s.N_Steps_L             = sum(okStep & St.Side == "Left");
s.N_Steps_R             = sum(okStep & St.Side == "Right");
s.ContactTime_ms        = meanOf(G.ContactTime_ms(okCon));
s.N_Contacts            = sum(okCon);
s.N_Contacts_L          = sum(okCon & G.Side == "Left");
s.N_Contacts_R          = sum(okCon & G.Side == "Right");
s.USW_deg               = meanOf(S.USW_deg(okUSW));      % pooled L + R strikes
s.USW_SD_deg            = sdOf(S.USW_deg(okUSW));
s.N_USW                 = sum(okUSW);
s.N_USW_L               = sum(okUSW & S.Side == "Left");
s.N_USW_R               = sum(okUSW & S.Side == "Right");
s.SHV_HalfAmplitude_deg = meanOf(amp);
s.SHV_SD_deg            = sdOf(amp);
s.N_SHVCycles           = numel(amp);
s.N_KneeCycles_L        = K.NLeft;   s.N_KneeCycles_R = K.NRight;
s.N_HipCycles_L         = H.NLeft;   s.N_HipCycles_R  = H.NRight;
T.summary = struct2table(s);

% Normalised gait cycle (101 points)
T.cycles = table(repmat(incline,101,1), (0:100)', K.Left, K.Right, K.Mean, ...
    H.Left, H.Right, H.Mean, 'VariableNames', {'Incline_percent','Cycle_percent', ...
    'Knee_L_deg','Knee_R_deg','Knee_Mean_deg','Hip_L_deg','Hip_R_deg','Hip_Mean_deg'});

% Event tables
T.footStrikes = addIncline(S,  incline);
T.contacts    = addIncline(G,  incline);
T.steps       = addIncline(St, incline);
T.shvCycles   = table(repmat(incline,numel(amp),1), (1:numel(amp))', ...
    D.frame(c0), D.frame(c1), t(c0), t(c1), amp, 'VariableNames', ...
    {'Incline_percent','Cycle','StartFrame','EndFrame','Start_s','End_s','HalfAmplitude_deg'});

% Time series (one row per frame)
T.timeSeries = table(D.frame, t, knee(:,1), knee(:,2), hip(:,1), hip(:,2), ...
    usw(:,1), usw(:,2), shv, clipped(:,1), clipped(:,2), ...
    any(J.quality.pelvis.flag,2), any(J.quality.thorax.flag,2), ...
    'VariableNames', {'Frame','Time_s','Knee_L_deg','Knee_R_deg','Hip_L_deg', ...
    'Hip_R_deg','USW_L_deg','USW_R_deg','SHV_deg','KneeClipped_L','KneeClipped_R', ...
    'PelvisReconstructed','ThoraxReconstructed'});

% Joint centres [mm]
T.centres = table(D.frame, t, 'VariableNames', {'Frame','Time_s'});
for c = fieldnames(J.centres)'
    xyz = J.centres.(c{1});
    T.centres.([c{1} '_X_mm']) = xyz(:,1);
    T.centres.([c{1} '_Y_mm']) = xyz(:,2);
    T.centres.([c{1} '_Z_mm']) = xyz(:,3);
end

% Quality control
dev = J.quality.pelvisGeometryDeviation_mm;
if any(dev > 10)
    warning('%s: pelvis marker distances differ from calibration by > 10 mm in %d frames.', ...
        label, sum(dev > 10));
end
q.Incline_percent     = incline;
q.Frames              = numel(t);
q.InvalidKnee_L       = sum(~isfinite(knee(:,1)));  q.InvalidKnee_R = sum(~isfinite(knee(:,2)));
q.InvalidHip_L        = sum(~isfinite(hip(:,1)));   q.InvalidHip_R  = sum(~isfinite(hip(:,2)));
q.InvalidUSW_L        = sum(~isfinite(usw(:,1)));   q.InvalidUSW_R  = sum(~isfinite(usw(:,2)));
q.InvalidSHV          = sum(~isfinite(shv));
q.KneeClipped_L       = sum(clipped(:,1));          q.KneeClipped_R = sum(clipped(:,2));
q.PelvisReconstructed = sum(any(J.quality.pelvis.flag,2));
q.ThoraxReconstructed = sum(any(J.quality.thorax.flag,2));
q.PelvisDeviation10mm = sum(dev > 10);
q.FootStrikes_L       = sum(S.Side == "Left");      q.FootStrikes_R = sum(S.Side == "Right");
q.USWOutliers_L       = sum(S.Outlier & S.Side == "Left");
q.USWOutliers_R       = sum(S.Outlier & S.Side == "Right");
q.MissingMarkers      = strjoin(D.missingMarkers, ";");
T.qc = struct2table(q);
end


%% -----------------------------------------------------------------------
%  A1  Input
%  -----------------------------------------------------------------------

function [D, E] = readViconCSV(path)
% Reads a Vicon Nexus ASCII export: the "Trajectories" block (marker XYZ in
% mm) and the optional "Events" block (foot strike / foot off per side).
% Missing or all-zero coordinates become NaN; absent model markers are
% added as NaN columns and listed in D.missingMarkers.
assert(isfile(path), 'File not found: %s', path);
L = regexp(fileread(path), '\r\n|\n|\r', 'split');
L = regexprep(L, '^\x{FEFF}', '');                     % byte-order mark
row = @(k) strtrim(strsplit(L{k}, ',', 'CollapseDelimiters', false));
tr = find(startsWith(strtrim(L), 'Trajectories'), 1);
assert(~isempty(tr), 'No Trajectories block in %s', path);

% Trajectories: rate (row +1), labels (+2), units (+4), data (+5 ...)
D.fs = str2double(strtok(L{tr+1}, ','));
assert(isfinite(D.fs) && D.fs > 0, 'Invalid sample rate in %s', path);
labels = row(tr+2);  units = row(tr+4);  nc = numel(labels);
data = nan(numel(L)-tr-4, nc);  n = 0;
for k = tr+5:numel(L)
    v = str2double(strsplit(L{k}, ',', 'CollapseDelimiters', false));
    if numel(v) < 2 || ~isfinite(v(1)), break; end      % end of block
    n = n + 1;  m = min(nc, numel(v));  data(n,1:m) = v(1:m);
end
assert(n > 0, 'No trajectory frames in %s', path);
data = data(1:n,:);
D.frame = data(:,1);
D.time  = (D.frame - 1)/D.fs;                          % Vicon event time base
D.markers = struct();
for j = 3:nc-2
    name = regexprep(labels{j}, '.*:', '');            % strip "Subject:" prefix
    if isempty(name) || ~isvarname(name), continue; end
    assert(~isfield(D.markers, name), 'Duplicate marker %s in %s', name, path);
    assert(strcmp(units{j}, 'mm'), 'Marker units must be mm (%s).', name);
    xyz = data(:, j:j+2);
    xyz(~all(isfinite(xyz),2) | all(xyz == 0, 2), :) = NaN;
    D.markers.(name) = xyz;
end
names = modelMarkers();
D.missingMarkers = string(names(~isfield(D.markers, names)));
for m = D.missingMarkers
    D.markers.(char(m)) = nan(n,3);
end

% Events: header row with "Context", "Name", "Time (s)" above the trajectories
E = struct('LeftStrike', zeros(0,1), 'RightStrike', zeros(0,1), ...
           'LeftOff',    zeros(0,1), 'RightOff',    zeros(0,1));
hdr = [];
for k = 1:tr-1
    if all(ismember({'context','name','time (s)'}, lower(row(k)))), hdr = k; break; end
end
if isempty(hdr), return; end
h  = lower(row(hdr));
cS = find(strcmp(h, 'context'), 1);
cN = find(strcmp(h, 'name'), 1);
cT = find(strcmp(h, 'time (s)'), 1);
for k = hdr+1:tr-1
    c = row(k);
    if numel(c) < max([cS cN cT]), continue; end
    side = lower(c{cS});  ev = lower(c{cN});  t = str2double(c{cT});
    if ~isfinite(t), continue; end
    if     any(strcmp(side, {'left','l'})),  s = 'Left';
    elseif any(strcmp(side, {'right','r'})), s = 'Right';
    else,  continue;  end
    if     strcmp(ev, 'foot strike'), E.([s 'Strike'])(end+1,1) = t;
    elseif strcmp(ev, 'foot off'),    E.([s 'Off'])(end+1,1)    = t;
    end
end
for f = fieldnames(E)'
    E.(f{1}) = reshape(unique(E.(f{1})), [], 1);        % sorted, no duplicates
end
end


function A = readAnthropometry(path)
% Anthropometry file "key;value;unit" (decimal comma allowed).
% Lengths in cm or m are converted to mm.
assert(isfile(path), 'Missing anthropometry: %s', path);
A = struct();
for line = regexp(fileread(path), '\r\n|\n|\r', 'split')
    r = strsplit(line{1}, ';', 'CollapseDelimiters', false);
    if numel(r) < 2, continue; end
    key   = regexprep(strtrim(r{1}), '^[\x{FEFF}$\s]+', '');
    value = str2double(strrep(strtrim(r{2}), ',', '.'));
    if ~isvarname(key) || ~isfinite(value), continue; end
    assert(~isfield(A, key), 'Duplicate anthropometry parameter: %s', key);
    unit = '';  if numel(r) >= 3, unit = lower(strtrim(r{3})); end
    if strcmp(unit, 'cm'), value = value*10; elseif strcmp(unit, 'm'), value = value*1000; end
    A.(key) = value;
end
end


function A = completeAnthropometry(A, D, id, cfg)
% Checks required parameters and fills optional ones with defined rules.
req = {'Marker','LLegLength','RLegLength','LKneeWidth','RKneeWidth', ...
       'LAnkleWidth','RAnkleWidth','LShoulderOffset','RShoulderOffset'};
miss = req(~isfield(A, req));
assert(isempty(miss), 'Missing anthropometry: %s', strjoin(miss, ', '));
assert(A.Marker > 0 && A.LLegLength > 0 && A.RLegLength > 0, 'Invalid lengths.');

% Inter-ASIS distance: measured in the static trial if not given
if ~isfield(A, 'InterAsisDistance') || A.InterAsisDistance <= 0
    A.InterAsisDistance = meanValid(vecnorm(D.markers.LASI - D.markers.RASI, 2, 2));
end
for s = 'LR'
    % ASIS–trochanter distance: regression on leg length (Davis et al. 1991)
    key = [s 'AsisTrocanterDistance'];
    if ~isfield(A, key) || A.(key) <= 0, A.(key) = 0.1288*A.([s 'LegLength']) - 48.56; end
    for f = {'ThighRotation','ShankRotation','TibialTorsion'}
        if ~isfield(A, [s f{1}]), A.([s f{1}]) = 0; end
    end
    assert(A.([s 'KneeWidth']) > 0 && A.([s 'AnkleWidth']) > 0, 'Invalid joint width.');
    assert(abs(A.([s 'ThighRotation'])) < 1e-10 && abs(A.([s 'ShankRotation'])) < 1e-10, ...
        'Non-zero THI/TIB wand offsets are not implemented.');
end

% Shoe drop from the settings table (replaces SoleDelta of the CSV)
k = find(cfg.shoes.Participant == id);
assert(numel(k) == 1, 'No shoe drop defined for %s in cfg.shoes.', id);
A.LSoleDelta = cfg.shoes.Drop_mm(k);
A.RSoleDelta = cfg.shoes.Drop_mm(k);
A.Shoe = cfg.shoes.Shoe(k);
fprintf('Shoe drop %g mm (%s)\n', A.LSoleDelta, A.Shoe);
end


function v = readTreadmillSpeed(id, cfg)
% Treadmill speed [m/s] from the individual running pace in Excel.
xlsx = cfg.paceFile;
assert(isfile(xlsx), 'Pace file missing: %s', xlsx);
X = readcell(xlsx, 'Sheet', cfg.pace.sheet, 'Range', cfg.pace.range);
hit = find(strcmpi(strtrim(string(X(:,1))), id));
assert(numel(hit) == 1, '%s must appear exactly once in column A of %s.', id, xlsx);
v = 1000/parsePace(X{hit, cfg.pace.column}, cfg.pace.numericFormat);
fprintf('Treadmill speed %.3f m/s (%.2f km/h)\n', v, 3.6*v);
end


function s = parsePace(v, numericFormat)
% Pace in seconds per km. Excel may deliver text ("6:50"), a duration, a
% datetime or a day fraction. If 6:50 was stored as the clock time 06:50
% ("hh:mm"), its "hours" are really minutes, hence the factor 1/60.
scale = 1;  if numericFormat == "hh:mm", scale = 1/60; end
if isduration(v)
    s = seconds(v)*scale;
elseif isdatetime(v)
    s = (hour(v)*3600 + minute(v)*60 + second(v))*scale;
elseif isnumeric(v) && isscalar(v)
    assert(v > 0 && v < 1, 'Numeric pace must be an Excel time (fraction of a day).');
    s = v*86400*scale;
else
    tok = regexp(char(strtrim(string(v))), '^(\d+):(\d{1,2}(?:[.,]\d+)?)$', 'tokens', 'once');
    assert(~isempty(tok), 'Pace not readable: %s (expected min:s, e.g. 6:50).', string(v));
    sec = str2double(strrep(tok{2}, ',', '.'));
    assert(sec < 60, 'Seconds of the pace must be < 60.');
    s = str2double(tok{1})*60 + sec;
end
assert(isfinite(s) && s > 0, 'Invalid pace.');
end


function path = findInputFile(dataDir, id, suffix)
% suffix includes the underscore, e.g. "_Cal.csv". The file named
% <id><suffix> is preferred. "" when the folder has no such file.
preferred = fullfile(dataDir, id + suffix);
if isfile(preferred), path = string(preferred); return; end
f = dir(fullfile(dataDir, "*" + suffix));
f = f(~[f.isdir]);
if isempty(f), path = ""; return; end
assert(numel(f) == 1, ['More than one %s file in %s. Leave only the file ' ...
    'for this participant, or name it %s%s.'], suffix, dataDir, id, suffix);
path = string(fullfile(f(1).folder, f(1).name));
end


function A = loadAnthropometry(dataDir, id, cfg)
% CSV in the data folder when it exists. Otherwise the participant workbook,
% then a dialog for every Plug-in Gait value that is still missing.
path = findInputFile(dataDir, id, "_Anthropometrie.csv");
if path == ""
    path = findCsvByToken(dataDir, "anthrop");
end
if path ~= ""
    A = readAnthropometry(path);
    fprintf('Anthropometry file %s\n', path);
else
    fprintf(['No anthropometry file in %s.\n' ...
        'Known values are read from the participant workbook; the rest are requested.\n'], dataDir);
    A = anthropometryFromWorkbook(id, cfg);
end
A = promptMissingAnthropometry(A, id);
if isempty(A)
    error('Anthropometry entry was cancelled, so %s was not processed.', id);
end
end


function A = anthropometryFromWorkbook(id, cfg)
% Knee width, ankle width and inter-ASIS, when the Participants sheet has them.
% Leg length, marker diameter and shoulder offset are not in that sheet.
A = struct();
try
    X = readcell(cfg.paceFile, 'Sheet', cfg.pace.sheet);
catch
    return;
end
hdrRow = headerRowOf(X, "Participant ID");
if isempty(hdrRow), return; end
hdr = headerStrings(X, hdrRow);
hit = find(strcmpi(columnText(X, 1), id));
hit = hit(hit > hdrRow);
if numel(hit) ~= 1, return; end
row = X(hit(1), :);
pairs = ["knee width l", "LKneeWidth"; "knee width r", "RKneeWidth"; ...
         "ankle width l", "LAnkleWidth"; "ankle width r", "RAnkleWidth"; ...
         "inter-asi", "InterAsisDistance"];
for k = 1:size(pairs, 1)
    c = find(contains(lower(hdr), pairs(k, 1)), 1);
    if isempty(c), continue; end
    v = numberFromCell(row{c});
    if isfinite(v) && v > 0, A.(pairs(k, 2)) = v; end
end
c = find(strcmpi(hdr, "Notes"), 1);
if ~isempty(c)
    tok = regexp(char(cellText(row{c})), '^(\d+(?:[.,]\d+)?)\s*mm$', 'tokens', 'once');
    if ~isempty(tok), A.Marker = str2double(strrep(tok{1}, ',', '.')); end
end
end


function A = promptMissingAnthropometry(A, id)
% Asks only for required Plug-in Gait values that are still empty. Shoulder
% offsets may be zero; every other value must be positive and in millimetres.
fields = { ...
    'Marker',            'Marker diameter [mm]',          true; ...
    'LLegLength',        'Left leg length [mm]',          true; ...
    'RLegLength',        'Right leg length [mm]',         true; ...
    'LKneeWidth',        'Left knee width [mm]',          true; ...
    'RKneeWidth',        'Right knee width [mm]',         true; ...
    'LAnkleWidth',       'Left ankle width [mm]',         true; ...
    'RAnkleWidth',       'Right ankle width [mm]',        true; ...
    'LShoulderOffset',   'Left shoulder offset [mm]',     false; ...
    'RShoulderOffset',   'Right shoulder offset [mm]',    false};
missing = false(size(fields, 1), 1);
defaults = cell(size(fields, 1), 1);
for k = 1:size(fields, 1)
    key = fields{k, 1};
    if isfield(A, key) && acceptsAnthro(key, A.(key), fields{k, 3})
        defaults{k} = num2str(A.(key));
    else
        defaults{k} = '';
        missing(k) = true;
    end
end
if ~any(missing), return; end
answer = inputdlg(fields(missing, 2), "Anthropometry for " + id + " [mm]", ...
    [1 60], defaults(missing));
if isempty(answer), A = []; return; end
idx = find(missing);
for j = 1:numel(idx)
    k = idx(j);
    v = str2double(strrep(strtrim(answer{j}), ',', '.'));
    if ~acceptsAnthro(fields{k, 1}, v, fields{k, 3})
        error('Enter a valid number of millimetres for %s.', fields{k, 2});
    end
    checkAnthroRange(fields{k, 1}, v);
    A.(fields{k, 1}) = v;
end
end


function ok = acceptsAnthro(key, v, mustBePositive)
ok = isfinite(v) && (v > 0 || (~mustBePositive && v >= 0));
if strcmp(key, 'Marker'), ok = ok && v >= 5 && v <= 30; end
end


function checkAnthroRange(key, v)
if contains(key, 'LegLength') && (v < 400 || v > 1400)
    error('Leg length %g mm is outside 400–1400 mm. Enter millimetres, not centimetres.', v);
end
if contains(key, 'Width') && v > 250
    error('%s of %g mm is larger than 250 mm.', key, v);
end
end


function path = resolveCalibration(dataDir, id)
% Standing trial used for the individual zeros and the shoe-drop foot offset.
path = findInputFile(dataDir, id, "_Cal.csv");
if path == "", path = findCsvByToken(dataDir, "cal"); end
if path ~= ""
    fprintf('Calibration file %s\n', path);
    return;
end
[file, folder] = uigetfile({'*.csv';'*.*'}, ...
    'No static calibration in this folder. Select the standing calibration trial.', ...
    fullfile(dataDir, '*.csv'));
if isequal(file, 0)
    error(['No static calibration trial was found in %s, and none was selected. ' ...
        'A standing calibration CSV is required.'], dataDir);
end
path = string(fullfile(folder, file));
fprintf('Calibration file %s\n', path);
end


function path = findCsvByToken(dataDir, token)
% One CSV whose name contains token as a whole word (Cal, Anthropometrie).
f = dir(fullfile(dataDir, '*.csv'));
f = f(~[f.isdir]);
keep = false(numel(f), 1);
pat = ['(^|[^a-z])' char(token) '([^a-z]|$)'];
for k = 1:numel(f)
    keep(k) = ~isempty(regexp(lower(f(k).name), pat, 'once'));
end
f = f(keep);
if isempty(f), path = ""; return; end
if numel(f) == 1
    path = string(fullfile(f(1).folder, f(1).name));
    return;
end
[ix, ok] = listdlg('PromptString', "Several files match """ + token + """. Choose one.", ...
    'SelectionMode', 'single', 'ListString', {f.name}, 'Name', 'Select file', ...
    'ListSize', [420 200]);
if ~ok, path = ""; return; end
path = string(fullfile(f(ix).folder, f(ix).name));
end


function T = listTrials(rawDir, id, cfg)
% Incline trials are either named with the incline (_12 = 12.5 %) or named
% like the Interval Log (JUM 02.csv = trial JUM02 of this participant).
% Calibration, anthropometry and rest recordings (R1, R2, ...) are skipped.
% Files named <id>_* are used exclusively when the folder contains any.
f = dir(fullfile(rawDir, '*.csv'));
f = f(~[f.isdir]);
own = false(numel(f), 1);
for k = 1:numel(f)
    own(k) = startsWith(string(f(k).name), id + "_", 'IgnoreCase', true);
end
if any(own), f = f(own); end
log = readIntervalLog(id, cfg);
Label = strings(0,1);  Incline = zeros(0,1);  File = strings(0,1);
for k = 1:numel(f)
    stem = regexprep(f(k).name, '\.csv$', '', 'ignorecase');
    if isReservedRecording(stem), continue; end
    [x, lab] = inclineOfRecording(stem, log);
    if ~isfinite(x)
        warning('%s: incline not recognised – skipped.', f(k).name);
        continue;
    end
    x = protocolIncline(x);
    if ~any(abs(cfg.inclines - x) < 1e-8)
        warning('%s: incline %g %% not in cfg.inclines – skipped.', f(k).name, x);
        continue;
    end
    Label(end+1,1) = lab;  Incline(end+1,1) = x;            %#ok<AGROW>
    File(end+1,1)  = fullfile(f(k).folder, f(k).name);     %#ok<AGROW>
end
assert(~isempty(Incline), 'No incline trials found in %s', rawDir);
assert(numel(unique(Incline)) == numel(Incline), 'Duplicate incline trials in %s', rawDir);
T = sortrows(table(Label, Incline, File), 'Incline');
end


function [x, lab] = inclineOfRecording(stem, log)
% Interval-log name first (JUM 02 -> JUM02), otherwise a trailing incline number.
x = NaN;  lab = "";
key = trialKey(stem);
hit = find(log.key == key);
if numel(hit) == 1
    x = log.incline(hit);  lab = key;  return;
end
tok = regexp(char(stem), '[_\s](\d+([.,]\d+)?)$', 'tokens', 'once');
if isempty(tok), return; end
lab = string(tok{1});
x = str2double(strrep(tok{1}, ',', '.'));
end


function log = readIntervalLog(id, cfg)
% Gradients actually run, from the Interval Log sheet of the pace workbook.
log = struct('key', strings(0,1), 'incline', zeros(0,1));
try
    X = readcell(cfg.paceFile, 'Sheet', "Interval Log");
catch
    return;
end
hdrRow = headerRowOf(X, "Participant ID");
if isempty(hdrRow), return; end
hdr = headerStrings(X, hdrRow);
pCol = find(strcmpi(hdr, "Participant ID"), 1);
gCol = find(strcmpi(hdr, "Gradient [%]"), 1);
tCol = find(strcmpi(hdr, "EMG file / trial"), 1);
if isempty(pCol) || isempty(gCol) || isempty(tCol), return; end
current = "";
for r = hdrRow+1:size(X, 1)
    p = cellText(X{r, pCol});
    if p ~= "", current = p; end
    if ~strcmpi(current, id), continue; end
    key = trialKey(cellText(X{r, tCol}));
    g = numberFromCell(X{r, gCol});
    if key == "" || ~isfinite(g), continue; end
    log.key(end+1, 1) = key;  log.incline(end+1, 1) = g; %#ok<AGROW>
end
end


function skip = isReservedRecording(stem)
low = lower(char(stem));
skip = contains(low, 'anthrop') || ~isempty(regexp(low, '(^|[^a-z])cal([^a-z]|$)', 'once')) ...
    || ~isempty(regexp(low, '(^|[^a-z])r\d+$', 'once'));
end


function key = trialKey(name)
key = upper(regexprep(char(string(name)), '\.csv$', '', 'ignorecase'));
key = string(regexprep(key, '[^A-Za-z0-9]', ''));
end


function row = headerRowOf(X, label)
row = [];
for r = 1:size(X, 1)
    if any(strcmpi(columnTextAt(X, r), label)), row = r; return; end
end
end


function hdr = headerStrings(X, row)
hdr = strings(1, size(X, 2));
for c = 1:size(X, 2)
    hdr(c) = cellText(X{row, c});
end
end


function s = columnText(X, col)
s = strings(size(X, 1), 1);
for r = 1:size(X, 1)
    s(r) = cellText(X{r, col});
end
end


function s = columnTextAt(X, row)
s = strings(1, size(X, 2));
for c = 1:size(X, 2)
    s(c) = cellText(X{row, c});
end
end


function s = cellText(v)
s = "";
if iscell(v)
    if isempty(v), return; end
    v = v{1};
end
if ismissing(v), return; end
if isnumeric(v)
    if isscalar(v) && isfinite(v), s = strtrim(string(v)); end
    return;
end
if isstring(v) || ischar(v)
    s = strtrim(string(v));
    if numel(s) ~= 1 || ismissing(s), s = ""; end
end
end


function v = numberFromCell(v)
if iscell(v)
    if isempty(v), v = NaN; return; end
    v = v{1};
end
if ismissing(v), v = NaN; return; end
if isnumeric(v)
    if ~isscalar(v) || ~isfinite(v), v = NaN; end
    return;
end
if isstring(v) || ischar(v)
    v = str2double(strrep(strtrim(char(string(v))), ',', '.'));
    return;
end
v = NaN;
end


function x = protocolIncline(x)
% File names use 12 and 17 for the protocol inclines 12.5 % and 17.5 %.
x(x == 12) = 12.5;
x(x == 17) = 17.5;
end


%% -----------------------------------------------------------------------
%  A2  Filter and static calibration
%  -----------------------------------------------------------------------

function D = filterMarkers(D, cfg)
% Zero-lag Butterworth low-pass (filtfilt). The design cut-off is corrected
% so that the two-pass filter has its -3 dB point at cfg.cutoffHz
% (Winter 2009). Each gap-free stretch is filtered separately; gaps are
% neither interpolated nor bridged, stretches too short for filtfilt stay raw.
fs = D.fs;
assert(cfg.cutoffHz > 0 && cfg.cutoffHz < fs/2, 'Cut-off must lie between 0 and fs/2.');
assert(all(diff(D.frame) == 1), 'Frames are not consecutive; filtering would be distorted.');
corr    = (2^(1/2) - 1)^(1/(2*cfg.filterOrder));        % 2 passes
fDesign = fs/pi * atan(tan(pi*cfg.cutoffHz/fs)/corr);
[b, a]  = butter(cfg.filterOrder, fDesign/(fs/2), 'low');
minLen  = 3*(max(numel(a), numel(b)) - 1) + 1;
for m = modelMarkers()
    xyz   = D.markers.(m{1});
    valid = all(isfinite(xyz), 2);
    edges = diff([false; valid; false]);
    for r = [find(edges == 1) find(edges == -1) - 1]'
        ix = r(1):r(2);
        if numel(ix) >= minLen, xyz(ix,:) = filtfilt(b, a, xyz(ix,:)); end
    end
    D.markers.(m{1}) = xyz;
end
end


function C = staticCalibration(D, A, cfg)
% Static reference of one participant:
%  - pelvis and thorax marker templates in their own segment frames
%    (used to reconstruct a single missing marker)
%  - foot offset angles: rotation between the uncorrected foot (AJC -> TOE)
%    and the sole-aligned foot (HEE -> TOE, heel raised by the shoe drop)
%  - mean static knee, hip, ankle and SHV angles = individual zero
idx = stableInterval(D, cfg.calibrationFrames);
Ds  = subsetFrames(D, idx);
C.frames = Ds.frame;  C.sampleRate = D.fs;  C.anthropometry = A;
C.pelvisTemplate = localTemplate(Ds, pelvisMarkers(), @pelvisFrame);
C.thoraxTemplate = localTemplate(Ds, thoraxMarkers(), @(P) thoraxFrame(P, A.Marker/2));
if any(~isfinite(C.thoraxTemplate(:)))
    C.thoraxTemplate = [];
    warning('No complete thorax in the static trial: SHV not available.');
end

% Foot offsets (first two Cardan angles of FootUncorrected -> FootStatic)
M = buildModel(Ds, A, [], true);
for s = 'LR'
    a = nan(numel(idx), 2);
    for k = 1:numel(idx)
        r = cardanYXZ(M.R.([s 'FootUncorrected'])(:,:,k)' * M.R.([s 'FootStatic'])(:,:,k));
        a(k,:) = r(1:2);
    end
    C.([s 'FootOffset_rad']) = meanValid(a);
    assert(all(isfinite(C.([s 'FootOffset_rad']))), 'No valid static foot calibration (%s).', s);
end

% Reference angles with the same (corrected) model as the dynamic trials
Q = segmentAngles(buildModel(Ds, A, C, false));
C.kneeFlexion_deg       = meanValid(Q.knee);
C.hipFlexion_deg        = meanValid(Q.hip);
C.ankleDorsiflexion_deg = [circularMean(Q.ankle(:,1)) circularMean(Q.ankle(:,2))];
C.SHV_deg               = circularMean(Q.shv);
assert(all(isfinite([C.kneeFlexion_deg C.hipFlexion_deg C.ankleDorsiflexion_deg])), ...
    'Insufficient valid static frames for the reference angles.');
C.qc = table(Ds.frame, Q.knee(:,1), Q.knee(:,2), Q.hip(:,1), Q.hip(:,2), ...
    Q.ankle(:,1), Q.ankle(:,2), Q.shv, 'VariableNames', {'Frame', ...
    'KneeFlexion_L_deg','KneeFlexion_R_deg','HipFlexion_L_deg','HipFlexion_R_deg', ...
    'AnkleDorsiflexion_L_deg','AnkleDorsiflexion_R_deg','SHV_deg'});
end


function idx = stableInterval(D, bounds)
% Static window: the calmest (minimum summed squared frame-to-frame marker
% displacement) gap-free 2-s window. Windows with all 22 markers are
% preferred; otherwise only the 16 pelvis / lower-limb markers are required.
names = modelMarkers();
X = cell2mat(cellfun(@(m) D.markers.(m), names, 'UniformOutput', false));
legCols = 1:48;                                    % first 16 markers x 3
n = numel(D.frame);
lowValid = all(isfinite(X(:,legCols)), 2);
if ~isempty(bounds)
    assert(numel(bounds) == 2, 'cfg.calibrationFrames must be [first last].');
    idx = find(D.frame >= bounds(1) & D.frame <= bounds(2));
    assert(numel(idx) >= 10 && all(lowValid(idx)), 'Static interval incomplete or too short.');
    return;
end
w = min(round(2*D.fs), n);
assert(w >= 10, 'Static trial too short.');
okWin = @(valid) arrayfun(@(j) all(valid(j:j+w-1)) && all(diff(D.frame(j:j+w-1)) == 1), 1:n-w+1);
ok = okWin(all(isfinite(X), 2));
if ~any(ok)
    ok = okWin(lowValid);
    X  = X(:,legCols);
end
score = inf(1, n-w+1);
for j = find(ok)
    score(j) = sum(diff(X(j:j+w-1,:)).^2, 'all');
end
[best, j] = min(score);
assert(isfinite(best), 'No complete 2-s window in the static trial.');
idx = (j:j+w-1)';
end


function T = localTemplate(D, names, frameFcn)
% Mean marker positions expressed in the segment's own frame.
n = numel(D.frame);  L = nan(4, 3, n);
for k = 1:n
    P = quadAt(D, names, k);
    [O, R] = frameFcn(P);
    L(:,:,k) = (P - O)*R;
end
T = sum(L, 3)/n;
end


%% -----------------------------------------------------------------------
%  A3  Model
%  -----------------------------------------------------------------------

function J = buildModel(D, A, C, isStatic)
% Plug-in-Gait-oriented model (Davis et al. 1991). For every frame:
% joint centres [mm] in J.centres and segment rotation matrices in J.R
% (columns = local x/y/z axes in lab coordinates; x forward, y left, z up
% for pelvis/thorax; z along the segment for femur/tibia/foot).
%   isStatic = true  : static pass without templates; computes the
%                      uncorrected and the sole-aligned foot
%   isStatic = false : uses the calibration C (marker templates, foot offsets)
n = numel(D.frame);
for c = {'LHJC','RHJC','LKJC','RKJC','LAJC','RAJC','LSJC','RSJC'}
    J.centres.(c{1}) = nan(n,3);
end
for s = {'Pelvis','Thorax','LFemur','RFemur','LTibiaDistal','RTibiaDistal', ...
         'LTibiaProximal','RTibiaProximal','LFootUncorrected','RFootUncorrected', ...
         'LFootStatic','RFootStatic','LFoot','RFoot'}
    J.R.(s{1}) = nan(3,3,n);
end

% Fill one missing pelvis / thorax marker (rigid-body fit)
PT = [];  TT = [];
if ~isempty(C), PT = C.pelvisTemplate;  TT = C.thoraxTemplate; end
[PP, J.quality.pelvis] = reconstructQuad(D, pelvisMarkers(), PT, ~isStatic);
[TP, J.quality.thorax] = reconstructQuad(D, thoraxMarkers(), TT, ~isStatic);

% Pelvis geometry check: RMS difference of the six inter-marker distances
pairs    = [1 2; 1 3; 1 4; 2 3; 2 4; 3 4];
pairDist = @(P) vecnorm(P(pairs(:,1),:) - P(pairs(:,2),:), 2, 2);
J.quality.pelvisGeometryDeviation_mm = nan(n,1);
if ~isempty(C), refDist = pairDist(C.pelvisTemplate); end

% HJC constants (Davis et al. 1991)
theta = 0.5;  beta = 0.314;                                    % [rad]
cHip  = 0.115*(A.LLegLength + A.RLegLength)/2 - 15.3;          % [mm]

for k = 1:n
    % ---- Pelvis and lower limbs -------------------------------------------
    P = PP(:,:,k);
    if ~isempty(C) && all(isfinite(P(:)))
        J.quality.pelvisGeometryDeviation_mm(k) = sqrt(meanOf((pairDist(P) - refDist).^2));
    end
    [O, RP] = pelvisFrame(P);
    J.R.Pelvis(:,:,k) = RP;

    for s = 'LR'
        sg   = 1 - 2*(s == 'R');                % +1 left, -1 right
        thi  = D.markers.([s 'THI'])(k,:);   kne = D.markers.([s 'KNE'])(k,:);
        tib  = D.markers.([s 'TIB'])(k,:);   ank = D.markers.([s 'ANK'])(k,:);
        toe  = D.markers.([s 'TOE'])(k,:);   hee = D.markers.([s 'HEE'])(k,:);

        % Hip joint centre: fixed offset in the pelvis frame
        d   = A.([s 'AsisTrocanterDistance']) + A.Marker/2;
        off = [ cHip*cos(theta)*sin(beta) - d*cos(beta), ...
                sg*(A.InterAsisDistance/2 - cHip*sin(theta)), ...
               -cHip*cos(theta)*cos(beta) - d*sin(beta)];
        hjc = O + (RP*off')';

        % Knee and ankle joint centres: chord method
        kjc = chord(thi, hjc, kne, (A.([s 'KneeWidth'])  + A.Marker)/2);
        ajc = chord(tib, kjc, ank, (A.([s 'AnkleWidth']) + A.Marker)/2);

        % Segment frames
        RT = zyFrame(kjc - ajc, sg*(ank - ajc));                   % tibia (distal)
        RU = RT*rotZ(-sg*A.([s 'TibialTorsion'])*pi/180);          % untorsioned
        UF = zyFrame(toe - ajc, RU(:,2)');                         % foot AJC -> TOE
        J.R.([s 'Femur'])(:,:,k)            = zyFrame(hjc - kjc, sg*(kne - kjc));
        J.R.([s 'TibiaDistal'])(:,:,k)      = RT;
        J.R.([s 'TibiaProximal'])(:,:,k)    = RU;
        J.R.([s 'FootUncorrected'])(:,:,k)  = UF;
        if isStatic
            % Sole-aligned foot: heel raised by the shoe drop (heel - forefoot)
            hee(3) = toe(3) + A.([s 'SoleDelta']);
            J.R.([s 'FootStatic'])(:,:,k) = zyFrame(toe - hee, RU(:,2)');
        elseif ~isempty(C)
            a = C.([s 'FootOffset_rad']);
            J.R.([s 'Foot'])(:,:,k) = UF*rotY(a(1))*rotX(a(2));
        end
        J.centres.([s 'HJC'])(k,:) = hjc;
        J.centres.([s 'KJC'])(k,:) = kjc;
        J.centres.([s 'AJC'])(k,:) = ajc;
    end

    % ---- Thorax and shoulders ---------------------------------------------
    [Ot, RX] = thoraxFrame(TP(:,:,k), A.Marker/2);
    J.R.Thorax(:,:,k) = RX;
    for s = 'LR'
        sg   = 1 - 2*(s == 'R');
        sho  = D.markers.([s 'SHO'])(k,:);
        wand = Ot + sg*unit(cross(sho - Ot, RX(:,1)'))*100;        % virtual wand
        J.centres.([s 'SJC'])(k,:) = chord(wand, Ot, sho, ...
            -(A.([s 'ShoulderOffset']) + A.Marker/2));
    end
end
end


function [X, q] = reconstructQuad(D, names, template, useTrial)
% Fills ONE missing marker of a four-marker cluster by a rigid-body fit.
% Preferred references: the nearest complete frames of the same trial
% before and after (linear weighting in time); fallback: static template.
% q.source: 0 = nothing reconstructed, 1 = trial frames, 2 = template.
n = numel(D.frame);  raw = nan(4,3,n);
for a = 1:4, raw(a,:,:) = reshape(D.markers.(names{a})', 1, 3, n); end
X = raw;
q.flag = false(n,4);  q.rms = nan(n,1);  q.source = zeros(n,1);
complete = reshape(all(all(isfinite(raw), 1), 2), n, 1);

% Complete frames whose three remaining markers form a proper triangle
usable = false(n,4);
for miss = 1:4
    keep = setdiff(1:4, miss);
    for f = find(complete)'
        B = raw(keep,:,f);
        usable(f,miss) = norm(cross(B(2,:) - B(1,:), B(3,:) - B(1,:))) >= 1e-6;
    end
end

for k = 1:n
    good = all(isfinite(raw(:,:,k)), 2);
    if sum(good) ~= 3, continue; end
    miss = find(~good);
    pred = zeros(0,3);  err = [];  ref = [];
    if useTrial
        cand   = find(usable(:,miss));
        before = cand(find(cand < k, 1, 'last'));
        after  = cand(find(cand > k, 1, 'first'));
        for r = [before; after]'
            [Y, ok, e] = rigidFit(raw(:,:,k), raw(:,:,r));
            if ok, pred(end+1,:) = Y(miss,:); err(end+1) = e; ref(end+1) = r; end %#ok<AGROW>
        end
    end
    if numel(ref) == 2
        w = (D.frame(k) - D.frame(ref(1)))/(D.frame(ref(2)) - D.frame(ref(1)));
        X(miss,:,k) = (1-w)*pred(1,:) + w*pred(2,:);
        q.rms(k) = (1-w)*err(1) + w*err(2);  q.flag(k,miss) = true;  q.source(k) = 1;
    elseif numel(ref) == 1
        X(miss,:,k) = pred;  q.rms(k) = err;  q.flag(k,miss) = true;  q.source(k) = 1;
    elseif ~isempty(template)
        [Y, ok, e] = rigidFit(raw(:,:,k), template);
        if ok, X(:,:,k) = Y; q.rms(k) = e; q.flag(k,miss) = true; q.source(k) = 2; end
    end
end
end


function [P, ok, rmsErr] = rigidFit(P, T)
% Fits reference points T onto the three measured points of P (SVD,
% Kabsch) and fills the missing fourth point.
ok = false;  rmsErr = NaN;  good = all(isfinite(P), 2);
if sum(good) ~= 3 || any(~isfinite(T(:))), return; end
B = T(good,:);  V = P(good,:);
b = meanOf(B, 1);  v = meanOf(V, 1);  B0 = B - b;  V0 = V - v;
area = @(M) norm(cross(M(2,:) - M(1,:), M(3,:) - M(1,:)));
if area(B0) < 1e-6 || area(V0) < 1e-6, return; end              % degenerate
[U, ~, W] = svd(B0'*V0);
R = U*diag([1 1 det(U*W')])*W';                                  % proper rotation
rmsErr = sqrt(meanOf(sum((B0*R + v - V).^2, 2)));
P(~good,:) = (T(~good,:) - b)*R + v;
ok = true;
end


function [O, R] = pelvisFrame(P)
% Pelvis: origin mid-ASIS; y RASI -> LASI; z up; x forward.
O = (P(1,:) + P(2,:))/2;
y = unit(P(1,:) - P(2,:));
z = unit(cross(O - (P(3,:) + P(4,:))/2, y));
x = unit(cross(y, z));
R = [x' y' z'];
end


function [O, R] = thoraxFrame(P, radius)
% Thorax (markers C7, T10, CLAV, STRN): z up (mid STRN/T10 -> mid CLAV/C7),
% y left, x forward; origin = CLAV moved posterior by the marker radius.
c7 = P(1,:);  t10 = P(2,:);  clav = P(3,:);  strn = P(4,:);
z = unit((clav + c7 - strn - t10)/2);
f = (clav + strn - c7 - t10)/2;
y = unit(cross(z, f));
x = unit(cross(y, z));
R = [x' y' z'];
O = clav - radius*x;
end


function R = zyFrame(z, y)
% Orthonormal frame from a primary z axis and an auxiliary y direction.
z = unit(z);  x = unit(cross(y, z));  y = unit(cross(z, x));
R = [x' y' z'];
end


function jc = chord(wand, proximal, marker, offset)
% Plug-in-Gait chord function: joint centre at distance |offset| from the
% marker, in the plane (wand, proximal centre, marker), such that
% marker -> centre is perpendicular to centre -> proximal centre.
% The sign of offset selects the side of the solution.
v = proximal - marker;  L = norm(v);  n = unit(cross(wand - marker, v));
if ~all(isfinite([n v offset])) || L <= abs(offset), jc = nan(1,3); return; end
u = v/L;  q = offset/L;
jc = marker + offset*q*u + offset*sqrt(1 - q^2)*cross(n, u);
end


%% -----------------------------------------------------------------------
%  A3  Angles
%  -----------------------------------------------------------------------

function Q = segmentAngles(J)
% Raw joint angles (before static zeroing) from relative rotations,
% Cardan sequence Y-X-Z, first angle = sagittal plane:
%   knee  : Femur -> TibiaProximal                  (flexion positive)
%   hip   : Pelvis -> Femur, sign flipped           (flexion positive)
%   ankle : 90° - (TibiaDistal -> Foot)             (dorsiflexion positive)
%   SHV   : see shvAngle
n = size(J.R.Pelvis, 3);
Q.knee = nan(n,2);  Q.hip = nan(n,2);  Q.ankle = nan(n,2);  Q.shv = nan(n,1);
for k = 1:n
    P = J.R.Pelvis(:,:,k);
    for j = 1:2
        s = 'LR';  s = s(j);
        F = J.R.([s 'Femur'])(:,:,k);
        Q.knee(k,j)  =  sagittalAngle(F' * J.R.([s 'TibiaProximal'])(:,:,k));
        Q.hip(k,j)   = -sagittalAngle(P' * F);
        Q.ankle(k,j) =  wrap180(90 - sagittalAngle(J.R.([s 'TibiaDistal'])(:,:,k)' ...
                                                  * J.R.([s 'Foot'])(:,:,k)));
    end
    Q.shv(k) = shvAngle(J, k);
end
end


function a = sagittalAngle(R)
% First Cardan angle [deg] of R = Ry(a)*Rx(b)*Rz(c). NaN for non-finite or
% non-orthonormal matrices and at gimbal lock (|b| = 90°).
a = NaN;
if ~validRotation(R) || 1 - R(2,3)^2 < 1e-16, return; end
a = atan2d(R(1,3), R(3,3));
end


function a = cardanYXZ(R)
% All three Cardan angles [rad] of R = Ry(a1)*Rx(a2)*Rz(a3).
a = nan(1,3);
if ~all(isfinite(R(:))) || abs(R(2,3)) > 1 + 1e-8, return; end
x = asin(max(-1, min(1, -R(2,3))));
if abs(cos(x)) < 1e-8, return; end
a = [atan2(R(1,3), R(3,3)), x, atan2(R(2,1), R(2,2))];
end


function a = shvAngle(J, k)
% Shoulder–hip axis twist (own definition, not PiG SpineAngles):
%   n = trunk long axis      mid-HJC -> mid-SJC
%   p = pelvis axis          local pelvis y (pointing left)
%   s = shoulder axis        RSJC -> LSJC
% p and s are projected onto the plane normal to n; a = signed angle from
% p to s about n (positive = counter-clockwise seen from above).
a = NaN;
if ~validRotation(J.R.Pelvis(:,:,k)) || ~validRotation(J.R.Thorax(:,:,k)), return; end
c = J.centres;
n = unit((c.LSJC(k,:) + c.RSJC(k,:))/2 - (c.LHJC(k,:) + c.RHJC(k,:))/2);
p = J.R.Pelvis(:,2,k)';
s = unit(c.LSJC(k,:) - c.RSJC(k,:));
p = p - dot(p,n)*n;  s = s - dot(s,n)*n;
if ~all(isfinite([n p s])) || norm(p) < 1e-8 || norm(s) < 1e-8, return; end
p = p/norm(p);  s = s/norm(s);
a = atan2d(dot(n, cross(p, s)), dot(p, s));
end


%% -----------------------------------------------------------------------
%  A3  Event-based parameters
%  -----------------------------------------------------------------------

function C = normaliseCycles(t, angle, E, fs)
% Gait cycle = foot strike to the next foot strike of the same side.
% A cycle is used only with exactly one foot off in between, no missing
% angle values and no missing frames. Used cycles are resampled linearly
% to 0:100 %, averaged per side; the L/R mean weights both sides equally
% (if only one side is available, that side is used).
pct = (0:100)';
C.Left = nan(101,1);  C.Right = C.Left;  C.Mean = C.Left;  C.NLeft = 0;  C.NRight = 0;
sides = {'Left','Right'};
for j = 1:2
    strikes = E.([sides{j} 'Strike']);  offs = E.([sides{j} 'Off']);  y = angle(:,j);
    curves = zeros(101,0);
    for k = 1:numel(strikes)-1
        a = strikes(k);  b = strikes(k+1);
        if a < t(1)-1e-9 || b > t(end)+1e-9 || sum(offs > a & offs < b) ~= 1, continue; end
        ix = find(t <= a+1e-9, 1, 'last') : find(t >= b-1e-9, 1, 'first');
        if any(~isfinite(y(ix))) || any(diff(t(ix)) > 1.5/fs), continue; end
        tq = min(max(a + (b-a)*pct/100, t(ix(1))), t(ix(end)));
        c  = interp1(t(ix), y(ix), tq, 'linear');
        if all(isfinite(c)), curves(:,end+1) = c; end %#ok<AGROW>
    end
    C.(['N' sides{j}]) = size(curves, 2);
    if ~isempty(curves), C.(sides{j}) = sum(curves, 2)/size(curves, 2); end
end
if C.NLeft > 0 && C.NRight > 0, C.Mean = (C.Left + C.Right)/2;
elseif C.NLeft > 0,             C.Mean = C.Left;
elseif C.NRight > 0,            C.Mean = C.Right;
end
end


function S = sampleAtStrikes(t, angle, E, fs)
% USW at each foot strike: value of the exact frame, otherwise linear
% interpolation (with angle wrap) between the two neighbouring frames –
% never across data gaps.
S = table('Size', [0 4], 'VariableTypes', {'string','double','double','string'}, ...
    'VariableNames', {'Side','FootStrike_s','USW_deg','Status'});
sides = {'Left','Right'};
for j = 1:2
    y = angle(:,j);
    for q = E.([sides{j} 'Strike'])'
        v = NaN;  status = "Outside_recording";
        if q >= t(1)-1e-9 && q <= t(end)+1e-9
            [d, i] = min(abs(t - q));
            if d <= 1e-9
                v = y(i);
            else
                lo = find(t < q, 1, 'last');  hi = find(t > q, 1, 'first');
                if ~isempty(lo) && ~isempty(hi) && t(hi)-t(lo) <= 1.5/fs && all(isfinite(y([lo hi])))
                    v = wrap180(y(lo) + wrap180(y(hi) - y(lo))*(q - t(lo))/(t(hi) - t(lo)));
                end
            end
            if isfinite(v), status = "Valid"; else, v = NaN; status = "Missing_data"; end
        end
        S(end+1,:) = {string(sides{j}), q, v, status}; %#ok<AGROW>
    end
end
end


function S = screenStrikes(S, u, label)
% Robust outlier screening per side: limit = max(minDeviation,
% modifiedZ * MAD / 0.6745) around the median (Iglewicz & Hoaglin 1993).
% Afterwards a side is dropped if fewer than u.minPerSide strikes remain.
% Raw values stay in USW_Raw_deg; only accepted strikes keep USW_deg.
S.USW_Raw_deg = S.USW_deg;
S.Accepted = S.Status == "Valid";
S.Outlier  = false(height(S), 1);
S.Reason   = S.Status;  S.Reason(S.Accepted) = "";
for side = ["Left" "Right"]
    ix = find(S.Side == side & S.Accepted);
    if numel(ix) >= u.minForCheck
        v = S.USW_deg(ix);  med = median(v);
        limit = max(u.minDeviation_deg, u.modifiedZ*median(abs(v - med))/0.6745);
        bad = abs(v - med) > limit;
        S.Outlier(ix) = bad;
        if sum(bad)/numel(ix) > 0.25
            warning('%s %s: > 25 %% of foot strikes flagged – check markers/events.', label, side);
        end
        if u.excludeOutliers
            S.Accepted(ix(bad)) = false;  S.Reason(ix(bad)) = "Outlier_MAD";
        end
    elseif ~isempty(ix)
        warning('%s %s: only %d valid foot strikes – no outlier check.', label, side, numel(ix));
    end
    ix = find(S.Side == side & S.Accepted);
    if ~isempty(ix) && numel(ix) < u.minPerSide
        S.Accepted(ix) = false;  S.Reason(ix) = "Too_few_strikes_per_side";
        warning('%s %s: only %d accepted strikes – side excluded.', label, side, numel(ix));
    end
end
S.USW_deg(~S.Accepted) = NaN;
end


function [G, St] = gaitParameters(E, tmin, tmax, speed)
% Ground contact : foot strike to the single same-side foot off before
%                  the next same-side strike.
% Step           : two consecutive strikes of opposite sides (missing
%                  events are not bridged). Step length = treadmill
%                  speed * step time (steady-state treadmill running).
side = [repmat("Left", numel(E.LeftStrike), 1); repmat("Right", numel(E.RightStrike), 1)];
[time, o] = sort([E.LeftStrike; E.RightStrike]);    % stable: Left before Right
side = side(o);  n = numel(time);

% Contacts
G = table(side, time, nan(n,1), nan(n,1), repmat("Missing_or_multiple_Off", n, 1), ...
    'VariableNames', {'Side','Start_s','End_s','ContactTime_ms','Status'});
for i = 1:n
    s = char(side(i));
    nxt  = E.([s 'Strike']);  nxt = nxt(nxt > time(i));
    lim  = Inf;  if ~isempty(nxt), lim = nxt(1); end
    offs = E.([s 'Off']);  offs = offs(offs > time(i) & offs < lim);
    if numel(offs) ~= 1, continue; end
    G.End_s(i) = offs;
    if time(i) < tmin-1e-9 || offs > tmax+1e-9
        G.Status(i) = "Outside_recording";
    else
        G.Status(i) = "Valid";  G.ContactTime_ms(i) = 1000*(offs - time(i));
    end
end

% Steps (i = index of the second strike)
i  = (2:n)';  m = numel(i);
St = table(side(i), time(i-1), time(i), 'VariableNames', {'Side','Start_s','End_s'});
dt   = St.End_s - St.Start_s;
same = side(i) == side(i-1);
out  = St.Start_s < tmin-1e-9 | St.End_s > tmax+1e-9;
St.Status = repmat("Valid", m, 1);
St.Status(out)               = "Outside_recording";
St.Status(same)              = "Nonalternating_strikes";
St.Status(dt <= 0)           = "Nonpositive_interval";
ok = St.Status == "Valid";
St.StepTime_s = nan(m,1);  St.StepTime_s(ok) = dt(ok);
St.StepLength_m = speed*St.StepTime_s;
end


function [amp, startRow, endRow] = shvCycles(angle, frame, minDist, minProm)
% SHV oscillation cycles: maximum -> minimum -> maximum, detected with
% findpeaks within gap-free stretches (no missing values, consecutive
% frames, no angle jumps >= 180°). Half amplitude per cycle:
%   |(max_start + max_end)/2 - lowest minimum in between| / 2
amp = zeros(0,1);  startRow = zeros(0,1);  endRow = zeros(0,1);
valid = isfinite(angle);  N = numel(angle);  k = 1;
while k <= N
    if ~valid(k), k = k + 1; continue; end
    last = k;
    while last < N && valid(last+1) && frame(last+1) - frame(last) == 1 && ...
            abs(angle(last+1) - angle(last)) < 180
        last = last + 1;
    end
    seg = angle(k:last);
    if numel(seg) >= 2*minDist
        [~, mx] = findpeaks( seg, 'MinPeakDistance', minDist, 'MinPeakProminence', minProm);
        [~, mn] = findpeaks(-seg, 'MinPeakDistance', minDist, 'MinPeakProminence', minProm);
        for i = 1:numel(mx)-1
            inside = mn(mn > mx(i) & mn < mx(i+1));
            if isempty(inside), continue; end
            amp(end+1,1)      = abs((seg(mx(i)) + seg(mx(i+1)))/2 - min(seg(inside)))/2; %#ok<AGROW>
            startRow(end+1,1) = mx(i)   + k - 1;                                        %#ok<AGROW>
            endRow(end+1,1)   = mx(i+1) + k - 1;                                        %#ok<AGROW>
        end
    end
    k = last + 1;
end
end


function plotParticipantOverview(R, out, cfg)
% One overview figure per participant: knee and hip over the gait cycle,
% knee–hip coordination and USW at foot strike for all inclines.
inc = cfg.inclines;  col = inclineColors(numel(inc));  pct = 0:100;
fig = figure('Visible', onOff(cfg.showPlots), 'Color', 'w', ...
    'Units', 'centimeters', 'Position', [2 2 28 19]);
tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact');
title(tl, R.participant + " – Überblick", 'Interpreter', 'none');
ax = gobjects(4,1);
for k = 1:4, ax(k) = nexttile(tl); hold(ax(k), 'on'); grid(ax(k), 'on'); end
for i = 1:numel(inc)
    c = R.cycles(abs(R.cycles.Incline_percent - inc(i)) < 1e-8, :);
    if ~isempty(c)
        name = inclineLabel(inc(i)) + " %";
        plot(ax(1), pct, c.Knee_Mean_deg, 'Color', col(i,:), 'LineWidth', 1.4, 'DisplayName', name);
        plot(ax(2), pct, c.Hip_Mean_deg,  'Color', col(i,:), 'LineWidth', 1.4);
        plot(ax(3), c.Hip_Mean_deg, c.Knee_Mean_deg, 'Color', col(i,:), 'LineWidth', 1.4);
    end
    v = R.footStrikes.USW_deg(abs(R.footStrikes.Incline_percent - inc(i)) < 1e-8 & R.footStrikes.Accepted);
    if ~isempty(v)
        boxchart(ax(4), repmat(i, numel(v), 1), v, 'BoxFaceColor', col(i,:), 'MarkerStyle', 'none');
    end
end
xlabel(ax(1), 'Laufzyklus [%]');  ylabel(ax(1), 'Kniewinkel [°]');  xlim(ax(1), [0 100]);
xlabel(ax(2), 'Laufzyklus [%]');  ylabel(ax(2), 'Hüftwinkel [°]');  xlim(ax(2), [0 100]);
xlabel(ax(3), 'Hüftwinkel [°]');  ylabel(ax(3), 'Kniewinkel [°]');
xticks(ax(4), 1:numel(inc));  xticklabels(ax(4), inclineLabel(inc));  xlim(ax(4), [0 numel(inc)+1]);
xlabel(ax(4), 'Steigung [%]');    ylabel(ax(4), 'USW beim Foot Strike [°]');
legend(ax(1), 'Location', 'best');
savePlot(fig, out, R.participant + "_Overview", cfg);
end


%% =======================================================================
%  STAGE B – GROUP
%  =======================================================================

function groupAnalysis(outRoot, cfg)
% Group statistics from the participant summaries (Results/Pxx/Pxx_Results.mat).
gDir = fullfile(outRoot, 'Group');
if ~isfolder(gDir), mkdir(gDir); end
ids = cfg.participants(:);  nP = numel(ids);
R = cell(nP, 1);
for p = 1:nP
    f = fullfile(outRoot, ids(p), ids(p) + "_Results.mat");
    if isfile(f), s = load(f, 'R'); R{p} = s.R;
    else, warning('%s: no participant results – treated as missing.', ids(p)); end
end
assert(any(~cellfun(@isempty, R)), 'No participant results found in %s', outRoot);

% ---- B1  Scalar parameters ------------------------------------------------
fprintf('\n===== Group =====\n');
M = metricList();
allValues = cell(numel(M), 1);
for m = 1:numel(M)
    D = subjectValues(R, ids, cfg, M(m));
    S = [describe(D.Value,  D.Incline_percent, D.Used,               cfg.inclines, "Available")
         describe(D.Value,  D.Incline_percent, D.Used & D.Complete,  cfg.inclines, "CompleteCases")
         describe(D.Change, D.Incline_percent, D.ChangeValid,        cfg.inclines, "ChangeFromBaseline")];
    writetable(D, fullfile(gDir, M(m).name + "_SubjectValues.csv"));
    writetable(S, fullfile(gDir, M(m).name + "_Statistics.csv"));
    writetable(wideTable(D, ids, cfg.inclines), fullfile(gDir, M(m).name + "_Wide.csv"));
    plotScalar(D, "Value",  "Used",        S(S.Set == "Available", :),          M(m), false, gDir, cfg);
    plotScalar(D, "Change", "ChangeValid", S(S.Set == "ChangeFromBaseline", :), M(m), true,  gDir, cfg);
    a = S(S.Set == "Available", :);
    fprintf('%-12s N per incline: %s\n', M(m).name, strjoin(string(a.N'), ', '));
    allValues{m} = D;
end
allValues = vertcat(allValues{:});
writetable(allValues, fullfile(gDir, 'Group_SubjectValues_All.csv'));

% ---- B2  Gait-cycle curves --------------------------------------------------
curves = groupCurves(R, ids, gDir, cfg);
save(fullfile(gDir, 'Group_Data.mat'), 'allValues', 'curves', 'cfg', '-v7');
end


function M = metricList()
% Scalar parameters of the group analysis. value / n: columns of the
% participant summary; hasSides: N_..._L / N_..._R columns exist.
M = struct( ...
    'name',     {"Cadence", "StepLength", "ContactTime", "USW", "SHV"}, ...
    'value',    {'Cadence_steps_min', 'StepLength_m', 'ContactTime_ms', 'USW_deg', 'SHV_HalfAmplitude_deg'}, ...
    'n',        {'N_Steps', 'N_Steps', 'N_Contacts', 'N_USW', 'N_SHVCycles'}, ...
    'hasSides', {true, true, true, true, false}, ...
    'label',    {"Schrittfrequenz", "Schrittlänge", "Bodenkontaktzeit", "USW beim Foot Strike", "SHV-Halbamplitude"}, ...
    'unit',     {"Schritte/min", "m", "ms", "°", "°"}, ...
    'color',    {[0 .447 .741], [.85 .325 .098], [.15 .55 .35], [0 .447 .741], [.15 .55 .35]});
end


function D = subjectValues(R, ids, cfg, M)
% One row per participant and incline: value, counts, status, complete-case
% flag and the paired change from the participant's own baseline value.
inc = cfg.inclines(:);  nP = numel(ids);  nI = numel(inc);  N = nP*nI;
Participant = repelem(ids, nI);
Incline_percent = repmat(inc, nP, 1);
Value = nan(N,1);  N_Obs = nan(N,1);  N_Left = nan(N,1);  N_Right = nan(N,1);
Status = repmat("MissingResults", N, 1);
for p = 1:nP
    if isempty(R{p}), continue; end
    T = R{p}.summary;
    for i = 1:nI
        r = (p-1)*nI + i;
        k = find(abs(T.Incline_percent - inc(i)) < 1e-8);
        if isempty(k), Status(r) = "MissingIncline"; continue; end
        Value(r) = T.(M.value)(k);  N_Obs(r) = T.(M.n)(k);
        if M.hasSides
            N_Left(r) = T.([M.n '_L'])(k);  N_Right(r) = T.([M.n '_R'])(k);
        end
        Status(r) = "NoValidValue";
    end
end
Used = isfinite(Value) & N_Obs >= 1;
Status(Used) = "Included";
Status(Used & (N_Left == 0 | N_Right == 0)) = "IncludedSingleSide";

% Complete cases: valid at every incline
Complete = repelem(all(reshape(Used, nI, nP), 1)', nI);
if cfg.completeCasesOnly, Used = Used & Complete; end

% Paired change from the baseline incline (same participant)
Baseline = nan(N,1);  Change = nan(N,1);  ChangeValid = false(N,1);
SameSidesAsBaseline = false(N,1);
for p = 1:nP
    rows = (p-1)*nI + (1:nI)';
    b = rows(abs(inc - cfg.baseline) < 1e-8 & Used(rows));
    if isempty(b), continue; end
    Baseline(rows) = Value(b);
    v = rows(Used(rows));
    Change(v) = Value(v) - Value(b);  ChangeValid(v) = true;
    % NaN counts (no sides, e.g. SHV) compare as equal
    SameSidesAsBaseline(rows) = (N_Left(rows) > 0) == (N_Left(b) > 0) & ...
                                (N_Right(rows) > 0) == (N_Right(b) > 0);
end
Metric = repmat(M.name, N, 1);
D = table(Metric, Participant, Incline_percent, Value, N_Obs, N_Left, N_Right, ...
    Status, Used, Complete, Baseline, Change, ChangeValid, SameSidesAsBaseline);
end


function S = describe(values, incline, use, inc, setName)
% Descriptive statistics across participants per incline (participants
% weighted equally). SD with N-1, SEM = SD/sqrt(N). Quartiles: MATLAB
% default definition; whiskers: most extreme values within 1.5 IQR, at
% least the box edge. N_Outliers = values outside the whiskers (graphical
% only, nothing is excluded).
rows = nan(numel(inc), 14);
for i = 1:numel(inc)
    v = values(use & abs(incline - inc(i)) < 1e-8 & isfinite(values));
    n = numel(v);  rows(i,1:2) = [inc(i) n];
    if n == 0, continue; end
    m = sum(v)/n;  sd = sdOf(v);
    q = quartiles(v);  spread = q(3) - q(1);
    in = v(v >= q(1) - 1.5*spread & v <= q(3) + 1.5*spread);
    rows(i,3:14) = [m sd sd/sqrt(n) q(2) q(1) q(3) spread min(v) max(v) ...
                    min(q(1), min(in)) max(q(3), max(in)) n - numel(in)];
end
S = array2table(rows, 'VariableNames', {'Incline_percent','N','Mean','SD','SEM', ...
    'Median','Q1','Q3','IQR','Min','Max','WhiskerLow','WhiskerHigh','N_Outliers'});
S = addvars(S, repmat(setName, height(S), 1), 'Before', 1, 'NewVariableNames', 'Set');
end


function W = wideTable(D, ids, inc)
% Participants x inclines (for repeated-measures analyses elsewhere).
W = table(ids(:), 'VariableNames', {'Participant'});
for i = 1:numel(inc)
    col = nan(numel(ids), 1);
    for p = 1:numel(ids)
        r = D.Participant == ids(p) & abs(D.Incline_percent - inc(i)) < 1e-8 & D.Used;
        if any(r), col(p) = D.Value(r); end
    end
    W.(char("Incline_" + replace(string(inc(i)), '.', 'p'))) = col;
end
end


function plotScalar(D, valueVar, maskVar, S, M, isChange, gDir, cfg)
% Two figures per parameter: box plot (Q1–Q3, median, whiskers, group mean)
% and mean ± 1 SD between participants. Change plots omit the baseline.
inc = cfg.inclines;
if isChange
    keep = abs(inc - cfg.baseline) > 1e-8;
    inc = inc(keep);
    S = S(ismember(S.Incline_percent, inc), :);
    D = D(ismember(D.Incline_percent, inc), :);
end
if ~any(S.N > 0)
    warning('%s: no valid group values – no figure.', M.name); return;
end
use    = D.(maskVar) & isfinite(D.(valueVar));
nTotal = numel(unique(D.Participant(use)));
labels = inclineLabel(inc);
ttl  = M.label;  ylab = M.label + " [" + M.unit + "]";  suffix = "";
sub  = 'verfügbare Probanden je Steigung';
if isChange
    ref  = inclineLabel(cfg.baseline);
    ttl  = ttl + " – Veränderung gegenüber " + ref + " %";
    ylab = "Veränderung gegenüber " + ref + " % [" + M.unit + "]";
    sub  = 'gepaarte Differenzen innerhalb der Probanden';
    suffix = "_Change";
end
if cfg.completeCasesOnly, sub = 'vollständige Probanden'; end
head = sprintf('%s (n = %d)', ttl, nTotal);
c = M.color;

% Box plot
fig = figure('Visible', onOff(cfg.showPlots), 'Color', 'w', 'Units', 'centimeters', 'Position', [2 2 19 13]);
ax = axes(fig);  hold(ax, 'on');
if isChange, yline(ax, 0, '--', 'Color', [.45 .45 .45]); end
w = .24;
for i = find(S.N > 0)'
    patch(ax, [i-w i+w i+w i-w], [S.Q1(i) S.Q1(i) S.Q3(i) S.Q3(i)], c, ...
        'FaceAlpha', .2, 'EdgeColor', c, 'LineWidth', 1.2);
    plot(ax, [i-w i+w], [S.Median(i) S.Median(i)], 'Color', c, 'LineWidth', 1.8);
    plot(ax, [i i], [S.WhiskerLow(i) S.Q1(i)],  'Color', c);
    plot(ax, [i i], [S.Q3(i) S.WhiskerHigh(i)], 'Color', c);
    for y = [S.WhiskerLow(i) S.WhiskerHigh(i)]
        plot(ax, [i-.1 i+.1], [y y], 'Color', c);
    end
end
h = plot(ax, 1:numel(inc), S.Mean, 'kd-', 'MarkerFaceColor', 'k', 'LineWidth', 1, 'MarkerSize', 5);
legend(ax, h, 'Gruppenmittelwert', 'Location', 'best');
styleAxes(ax, 1:numel(inc), labels, [.4 numel(inc)+.6], ylab, {head, sub});
savePlot(fig, gDir, M.name + suffix + "_Boxplot", cfg);

% Mean ± SD
fig = figure('Visible', onOff(cfg.showPlots), 'Color', 'w', 'Units', 'centimeters', 'Position', [2 2 19 13]);
ax = axes(fig);  hold(ax, 'on');
if isChange, yline(ax, 0, '--', 'Color', [.45 .45 .45]); end
x  = inc(:);
h  = plot(ax, x, S.Mean, 'o-', 'Color', c, 'MarkerFaceColor', c, 'LineWidth', 1.5);
ok = S.N >= 2;
errorbar(ax, x(ok), S.Mean(ok), S.SD(ok), 'LineStyle', 'none', 'Color', c, 'LineWidth', 1.2, 'CapSize', 8);
legend(ax, h, 'Mittelwert ± 1 SD zwischen Probanden', 'Location', 'best');
styleAxes(ax, inc, labels, [min(inc)-.5 max(inc)+.5], ylab, {head, 'Mittelwert und Standardabweichung'});
savePlot(fig, gDir, M.name + suffix + "_MeanSD", cfg);
end


function G = groupCurves(R, ids, gDir, cfg)
% Group mean ± SD of the participants' L/R-mean gait-cycle curves (one
% curve per participant and incline). Coordination uses only participants
% with complete knee AND hip curves at that incline.
inc = cfg.inclines;  nI = numel(inc);  nP = numel(ids);  pct = (0:100)';
K = nan(101, nI, nP);  H = K;  meanK = nan(101, nI);  meanH = meanK;
for p = 1:nP
    if isempty(R{p}), continue; end
    cy = R{p}.cycles;
    for i = 1:nI
        sel = abs(cy.Incline_percent - inc(i)) < 1e-8;
        if sum(sel) == 101
            K(:,i,p) = cy.Knee_Mean_deg(sel);
            H(:,i,p) = cy.Hip_Mean_deg(sel);
        end
    end
end
G = table(pct, 'VariableNames', {'Cycle_percent'});
coordH = nan(101, nI);  coordK = nan(101, nI);
for i = 1:nI
    tag = char(replace(string(inc(i)), '.', '_'));
    k = reshape(K(:,i,:), 101, nP);  h = reshape(H(:,i,:), 101, nP);
    [m, sd, n] = acrossParticipants(k);
    G.(['Knee_Mean_' tag]) = m;  G.(['Knee_SD_' tag]) = sd;  G.(['Knee_N_' tag]) = n;
    meanK(:,i) = m; %#ok<AGROW>
    [m, sd, n] = acrossParticipants(h);
    G.(['Hip_Mean_' tag])  = m;  G.(['Hip_SD_' tag])  = sd;  G.(['Hip_N_' tag])  = n;
    meanH(:,i) = m; %#ok<AGROW>
    pair = all(isfinite(k) & isfinite(h), 1);
    if any(pair)
        coordK(:,i) = sum(k(:,pair), 2)/sum(pair);
        coordH(:,i) = sum(h(:,pair), 2)/sum(pair);
    end
    G.(['Coordination_N_' tag]) = repmat(sum(pair), 101, 1);
    fprintf('Gait cycles %5.1f %%: knee n = %d, hip n = %d, coordination n = %d\n', ...
        inc(i), G.(['Knee_N_' tag])(1), G.(['Hip_N_' tag])(1), sum(pair));
end
writetable(G, fullfile(gDir, 'GaitCycles_Group.csv'));

curvePlot(pct, meanK, inc, 'Laufzyklus [%]', 'Kniewinkel [°]', ...
    'Kniewinkel im normierten Laufzyklus', "Knee_GaitCycle_Group", gDir, cfg);
curvePlot(pct, meanH, inc, 'Laufzyklus [%]', 'Hüftwinkel [°]', ...
    'Hüftwinkel im normierten Laufzyklus', "Hip_GaitCycle_Group", gDir, cfg);
curvePlot(coordH, coordK, inc, 'Hüftwinkel [°]', 'Kniewinkel [°]', ...
    'Knie-Hüft-Koordination im normierten Laufzyklus', "KneeHip_Coordination_Group", gDir, cfg);
end


function [m, sd, n] = acrossParticipants(X)
% Point-wise mean, SD (N-1) and N over the columns of X, ignoring NaN.
ok = isfinite(X);  n = sum(ok, 2);
X0 = X;  X0(~ok) = 0;  m = sum(X0, 2)./n;  m(n == 0) = NaN;
d = X - m;  d(~ok) = 0;  sd = sqrt(sum(d.^2, 2)./(n - 1));  sd(n < 2) = NaN;
end


function curvePlot(x, y, inc, xlab, ylab, ttl, name, gDir, cfg)
% One line per incline (x and y: 101 x nInclines, or x a single column).
col = inclineColors(numel(inc));
fig = figure('Visible', onOff(cfg.showPlots), 'Color', 'w', 'Units', 'centimeters', 'Position', [2 2 30 20]);
ax = axes(fig);  hold(ax, 'on');
for i = 1:numel(inc)
    xi = x(:, min(i, size(x,2)));
    if all(isnan(y(:,i))), continue; end
    plot(ax, xi, y(:,i), 'LineWidth', 2.2, 'Color', col(i,:), 'DisplayName', inclineLabel(inc(i)) + " %");
end
grid(ax, 'on');  box(ax, 'on');  set(ax, 'FontSize', 22);
if strcmp(xlab, 'Laufzyklus [%]'), xlim(ax, [0 100]); xticks(ax, 0:10:100); end
xlabel(ax, xlab, 'FontSize', 26);  ylabel(ax, ylab, 'FontSize', 26);
title(ax, ttl, 'FontSize', 28, 'FontWeight', 'normal');
legend(ax, 'Location', 'best', 'FontSize', 22);
savePlot(fig, gDir, name, cfg);
end


%% =======================================================================
%  HELPERS
%  =======================================================================

function names = modelMarkers()
% The 22 model markers. Order matters: the first 16 are pelvis + legs.
names = {'LASI','RASI','LPSI','RPSI','LTHI','RTHI','LKNE','RKNE','LTIB','RTIB', ...
         'LANK','RANK','LHEE','RHEE','LTOE','RTOE','C7','T10','CLAV','STRN','LSHO','RSHO'};
end
function names = pelvisMarkers(), names = {'LASI','RASI','LPSI','RPSI'}; end
function names = thoraxMarkers(), names = {'C7','T10','CLAV','STRN'};   end

function P = quadAt(D, names, k)
P = [D.markers.(names{1})(k,:); D.markers.(names{2})(k,:); ...
     D.markers.(names{3})(k,:); D.markers.(names{4})(k,:)];
end

function D = subsetFrames(D, idx)
D.frame = D.frame(idx);  D.time = D.time(idx);
for f = fieldnames(D.markers)', D.markers.(f{1}) = D.markers.(f{1})(idx,:); end
end

function u = unit(v)
a = norm(v);
if ~all(isfinite(v)) || a < 1e-8, u = nan(1,3); else, u = v/a; end
end

function ok = validRotation(R)
ok = all(isfinite(R(:))) && norm(R'*R - eye(3), 'fro') < 1e-6 && abs(det(R) - 1) < 1e-6;
end

function R = rotX(a), R = [1 0 0; 0 cos(a) -sin(a); 0 sin(a) cos(a)]; end
function R = rotY(a), R = [cos(a) 0 sin(a); 0 1 0; -sin(a) 0 cos(a)]; end
function R = rotZ(a), R = [cos(a) -sin(a) 0; sin(a) cos(a) 0; 0 0 1]; end

function a = wrap180(a)
% Angle to [-180, 180).
a = mod(a + 180, 360) - 180;
end

function m = meanOf(x, dim)
% Arithmetic mean as sum/N: avoids clashes with other mean.m files on the
% MATLAB path. Empty input -> NaN. NaN values propagate (see meanValid).
if isempty(x), m = NaN; return; end
if nargin < 2, dim = find(size(x) ~= 1, 1); if isempty(dim), dim = 1; end, end
m = sum(x, dim)./size(x, dim);
end

function s = sdOf(x)
% Sample standard deviation (N-1); NaN for fewer than two values.
x = x(isfinite(x));  n = numel(x);  s = NaN;
if n > 1, s = sqrt(sum((x - sum(x)/n).^2)/(n - 1)); end
end

function m = meanValid(x)
% Column-wise mean of the finite values.
m = nan(1, size(x,2));
for k = 1:size(x,2), a = x(isfinite(x(:,k)), k); if ~isempty(a), m(k) = sum(a)/numel(a); end, end
end

function a = circularMean(x)
% Mean direction of angles [deg] (robust against the ±180° wrap).
x = x(isfinite(x))*pi/180;
if isempty(x), a = NaN; else, a = atan2d(sum(sin(x)), sum(cos(x))); end
end

function q = quartiles(v)
% Q1, median, Q3 – MATLAB default definition: sorted values at positions
% (i-0.5)/N, linear interpolation, constant beyond the ends.
v = sort(v(:));  n = numel(v);  h = n*[.25 .5 .75] + .5;  q = zeros(1,3);
for k = 1:3
    if h(k) <= 1, q(k) = v(1);
    elseif h(k) >= n, q(k) = v(end);
    else, lo = floor(h(k)); q(k) = v(lo) + (h(k) - lo)*(v(lo+1) - v(lo));
    end
end
end

function T = addIncline(T, incline)
T = addvars(T, repmat(incline, height(T), 1), 'Before', 1, 'NewVariableNames', 'Incline_percent');
end

function s = inclineLabel(x)
% 12.5 -> "12,5" (German decimal comma for axis labels).
s = replace(string(x), '.', ',');
end

function col = inclineColors(n)
% Fixed colours for the six protocol inclines (1, 5, 10, 12.5, 15, 17.5 %).
base = [0.3010 0.7450 0.9330; 0.4660 0.6740 0.1880; 0.0000 0.4470 0.7410; ...
        0.8500 0.3250 0.0980; 0.9290 0.6940 0.1250; 0.4940 0.1840 0.5560];
if n <= size(base,1), col = base(1:n,:); else, col = lines(n); end
end

function v = onOff(show)
if show, v = 'on'; else, v = 'off'; end
end

function styleAxes(ax, ticks, labels, xl, ylab, ttl)
set(ax, 'XTick', ticks, 'XTickLabel', cellstr(labels), 'TickLabelInterpreter', 'none', ...
    'FontName', 'Arial', 'FontSize', 11);
xtickangle(ax, 0);  xlim(ax, xl);
xlabel(ax, 'Steigung [%]');  ylabel(ax, ylab);
title(ax, ttl, 'Interpreter', 'none', 'FontWeight', 'normal');
grid(ax, 'on');  box(ax, 'off');
end

function savePlot(fig, folder, name, cfg)
for fmt = cfg.figureFormats
    file = fullfile(folder, name + "." + fmt);
    if fmt == "pdf", exportgraphics(fig, file, 'ContentType', 'vector');
    else,            exportgraphics(fig, file, 'Resolution', 300);
    end
end
if ~cfg.showPlots, close(fig); end
end

function paceFile = resolvePaceFile(scriptDir, cfg)
% The pace workbook stays with the script. The selected recording folder
% does not have to contain it.
candidates = [string(fullfile(scriptDir, cfg.pace.file)); ...
              string(fullfile(scriptDir, "data", cfg.pace.file))];
for k = 1:numel(candidates)
    if isfile(candidates(k)), paceFile = candidates(k); return; end
end
error('Pace file "%s" not found next to the script or in the data folder beside it.', cfg.pace.file);
end


function id = chooseParticipant(dataDir, cfg)
% Connects the selected recordings to one hardcoded participant. Shoe drop
% and running pace of that ID are the values used afterwards.
[~, folderName] = fileparts(dataDir);
files = dir(fullfile(dataDir, '*.csv'));
files = files(~[files.isdir]);
prompt = {sprintf('Selected data: %s (%d CSV files)', folderName, numel(files)), ...
    'Connect these files to a participant.', ...
    'The shoe drop and the running pace of the chosen ID are used.'};
ids = cfg.participants(:);
paceText = paceLabels(ids, cfg);
labels = strings(numel(ids), 1);
for k = 1:numel(ids)
    row = find(cfg.shoes.Participant == ids(k));
    assert(numel(row) == 1, 'No shoe defined for %s in cfg.shoes.', ids(k));
    labels(k) = ids(k) + "   |   drop " + cfg.shoes.Drop_mm(row) + " mm   |   " + ...
        cfg.shoes.Shoe(row) + paceText(k);
end
[ix, ok] = listdlg('PromptString', prompt, 'SelectionMode', 'single', ...
    'ListString', cellstr(labels), 'InitialValue', 1, ...
    'Name', 'Connect data to participant', 'ListSize', [720 300]);
if ~ok || isempty(ix), id = ""; else, id = ids(ix); end
end


function paceText = paceLabels(ids, cfg)
% One label suffix per ID, empty when that pace cannot be read.
paceText = repmat("", numel(ids), 1);
if ~isfield(cfg, 'paceFile') || ~isfile(cfg.paceFile), return; end
try
    X = readcell(cfg.paceFile, 'Sheet', cfg.pace.sheet, 'Range', cfg.pace.range);
catch
    return;
end
for k = 1:numel(ids)
    hit = find(strcmpi(strtrim(string(X(:,1))), ids(k)));
    if numel(hit) ~= 1, continue; end
    try
        sec = parsePace(X{hit, cfg.pace.column}, cfg.pace.numericFormat);
    catch
        continue;
    end
    paceText(k) = sprintf('   |   %.2f km/h', 3.6*1000/sec);
end
end
