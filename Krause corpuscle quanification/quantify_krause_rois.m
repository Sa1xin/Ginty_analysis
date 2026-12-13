function results = quantify_krause_rois()
% QUANTIFY_KRAUSE_ROIS Count corpuscles using ImageJ ROI filenames.
% Run: results = quantify_krause_rois;
%
% INPUT OPTIONS
%   ZIP: each selected ZIP is one sample containing C/S/U .roi files.
%        The containing folder name supplies the experimental group.
%   Loose ROI: all files selected in ONE dialog are ONE sample. Repeat the
%        selection for each additional sample. The folder supplies the group.
%        You must know which loose ROIs belong to each biological sample.
%
% A .roi filename beginning C, S, or U (case insensitive) counts as one
% Complex, Simple, or Unknown corpuscle. Numeric suffixes are identifiers,
% not counts. Other filenames are reported and excluded from the denominator.
% ROI geometry is not read; this measures corpuscle counts, not ROI area.
% Requires MATLAB R2016b or newer. No ImageJ ROI-reading toolbox is needed.

results = [];
records = struct('Animal', {}, 'Section', {}, 'Source', {}, ...
    'Complex', {}, 'Simple', {}, 'Unknown', {}, 'Total', {}, ...
    'ComplexPercent', {}, 'Ignored', {});
audit = struct('Animal', {}, 'Section', {}, 'Source', {}, ...
    'ROINames', {}, 'Labels', {}, 'IgnoredNames', {});
usedSources = strings(0,1);
startFolder = pwd;

while true
    mode = questdlg('Choose input for the next sample(s).', ...
        'Krause corpuscle quantification', ...
        'ROI ZIP files', 'Loose ROI files', 'Finish', 'ROI ZIP files');
    if isempty(mode) || strcmp(mode, 'Finish')
        break
    end
    if strcmp(mode, 'ROI ZIP files')
        filter = {'*.zip', 'ImageJ ROI sets (*.zip)'};
    else
        filter = {'*.roi', 'Individual ImageJ ROIs (*.roi)'};
    end
    [files, folder] = uigetfile(filter, ...
        'Select files (Ctrl/Shift for multiple selection)', ...
        startFolder, 'MultiSelect', 'on');
    if isequal(files, 0)
        continue
    end
    startFolder = folder;
    if ischar(files)
        files = {files};
    end
    paths = string(fullfile(folder, files(:)));
    if any(ismember(paths, usedSources))
        uiwait(warndlg('A selected file was already counted. Select only new files.', ...
            'Duplicate selection'));
        continue
    end
    [~, group] = fileparts(stripTrailingSeparator(folder));

    if strcmp(mode, 'Loose ROI files')
        response = inputdlg( ...
            {'Sample ID: all ROIs in this selection will be counted together.'}, ...
            'Name this sample', [1 70], {group});
        if isempty(response) || isempty(strtrim(response{1}))
            continue
        end
        sampleNames = {strtrim(response{1})};
        batches = {files(:)};
        sources = {strjoin(paths, ' | ')};
    else
        sampleNames = cell(numel(files), 1);
        batches = cell(numel(files), 1);
        sources = cell(numel(files), 1);
        for k = 1:numel(files)
            [~, sampleNames{k}] = fileparts(files{k});
            batches{k} = roiNamesFromZip(char(paths(k)));
            sources{k} = paths(k);
        end
    end

    for k = 1:numel(batches)
        sample = sampleNames{k};
        if ~isempty(records) && any(strcmp({records.Animal}, group) & ...
                strcmp({records.Section}, sample))
            error('Duplicate sample ID "%s" in group "%s". Use unique IDs.', ...
                sample, group);
        end
        names = string(batches{k}(:));
        labels = repmat("Ignored", size(names));
        for j = 1:numel(names)
            [~, stem] = fileparts(char(names(j)));
            stem = upper(stem);
            if ~isempty(stem)
                switch stem(1)
                    case 'C', labels(j) = "Complex";
                    case 'S', labels(j) = "Simple";
                    case 'U', labels(j) = "Unknown";
                end
            end
        end
        counts = [sum(labels == "Complex"), sum(labels == "Simple"), ...
            sum(labels == "Unknown")];
        total = sum(counts);
        percent = percentComplex(counts(1), total);
        ignoredNames = names(labels == "Ignored");

        fprintf('\nSample: %s\nSource: %s\nIgnored ROI files:\n', sample, string(sources{k}));
        disp(ignoredNames);

        records(end+1) = struct('Animal', string(group), ...
            'Section', string(sample), 'Source', string(sources{k}), ...
            'Complex', counts(1), 'Simple', counts(2), 'Unknown', counts(3), ...
            'Total', total, 'ComplexPercent', percent, ...
            'Ignored', numel(ignoredNames)); %#ok<AGROW>
        audit(end+1) = struct('Animal', string(group), ...
            'Section', string(sample), 'Source', string(sources{k}), ...
            'ROINames', names, 'Labels', labels, ...
            'IgnoredNames', ignoredNames); %#ok<AGROW>
        if ~isempty(ignoredNames)
            warning('Sample %s: excluded %d ROI names without a C/S/U prefix.', ...
                sample, numel(ignoredNames));
        end
        if total == 0
            warning('Sample %s has no C/S/U ROIs. Its percentage is NaN.', sample);
        end
    end
    usedSources = [usedSources; paths(:)]; %#ok<AGROW>
    % Collect all samples selected for the current group
    allSamples = struct2table(records);
    groupMask = allSamples.Animal == string(group);

    groupResults = struct();
    groupResults.perSample = allSamples(groupMask, :);

    % Group totals, pooled percentage, and sample averages
    groupResults.summary = struct2table( ...
        summarizeSamples(groupResults.perSample, group));

    % ROI filenames and classifications for this group
    groupResults.audit = audit([audit.Animal] == string(group));
    groupResults.denominator = 'Complex + Simple + Unknown';

    % Save in the folder containing this group's ROI ZIP files
    outputFile = fullfile(folder, [group '_ROI_quantification.mat']);
    save(outputFile, 'groupResults');

    fprintf('\nSaved group results: %s\n', outputFile);
end

if isempty(records)
    disp('No samples selected. No output saved.');
    return
end

perSample = struct2table(records);
groups = unique(perSample.Animal, 'stable');
groupRows = repmat(summarizeSamples(perSample, "All selected samples"), ...
    numel(groups), 1);
for k = 1:numel(groups)
    groupRows(k) = summarizeSamples( ...
        perSample(perSample.Animal == groups(k), :), groups(k));
end
perGroup = struct2table(groupRows);
overall = struct2table(summarizeSamples(perSample, "All selected samples"));

results = struct();
results.perSample = perSample;
results.perGroup = perGroup;
results.overall = overall;
results.audit = audit;
results.created = datestr(now, 30);
results.denominator = 'Complex + Simple + Unknown; ignored names excluded';
results.zeroCountPolicy = ...
    'Zero-total samples have NaN percent; excluded from mean percent, included in mean counts.';
results.sampleDefinition = ...
    'One ZIP or one batch of loose ROIs per sample; containing folder defines group.';

disp(perSample.Section);
disp('Counts and percentage for each sample:');
disp(perSample(:, {'Animal','Section','Complex','Simple','Unknown', ...
    'Total','ComplexPercent','Ignored'}));
disp('Summary for each experimental group:');
disp(perGroup);
% 
% [outName, outFolder] = uiputfile('*.mat', 'Save quantification results', ...
%     fullfile(startFolder, 'Krause_ROI_quantification.mat'));
% if isequal(outName, 0)
%     disp('Save cancelled. Results are still returned by this function.');
%     return
% end
% [~, ~, extension] = fileparts(outName);
% if ~strcmpi(extension, '.mat')
%     outName = [outName '.mat'];
% end
% save(fullfile(outFolder, outName), 'results');
% fprintf('Saved: %s\n', fullfile(outFolder, outName));
end

function names = roiNamesFromZip(zipPath)
% Isolated temporary directory; automatically cleaned even on failure.
workFolder = tempname;
mkdir(workFolder);
cleanup = onCleanup(@() rmdir(workFolder, 's')); %#ok<NASGU>
unzip(zipPath, workFolder);
entries = dir(fullfile(workFolder, '**', '*'));
names = cell(0, 1);
for j = 1:numel(entries)
    if entries(j).isdir
        continue
    end
    [~, stem, extension] = fileparts(entries(j).name);
    % Ignore macOS metadata copies inside ZIP archives.
    if strcmpi(extension, '.roi') && ~startsWith(stem, '._') && ...
            ~contains(entries(j).folder, [filesep '__MACOSX'])
        names{end+1,1} = entries(j).name; %#ok<AGROW>
    end
end
end

function row = summarizeSamples(t, name)
totals = [sum(t.Complex), sum(t.Simple), sum(t.Unknown)];
valid = ~isnan(t.ComplexPercent);
if any(valid)
    meanPercent = mean(t.ComplexPercent(valid));
else
    meanPercent = NaN;
end
row = struct('Animal', string(name), 'NSections', height(t), ...
    'NSectionsWithPercent', sum(valid), ...
    'TotalComplex', totals(1), 'TotalSimple', totals(2), ...
    'TotalUnknown', totals(3), 'TotalROIs', sum(totals), ...
    'PooledComplexPercent', percentComplex(totals(1), sum(totals)), ...
    'MeanComplex', mean(t.Complex), 'MeanSimple', mean(t.Simple), ...
    'MeanUnknown', mean(t.Unknown), 'MeanComplexPercent', meanPercent);
end

function value = percentComplex(nComplex, total)
value = NaN;
if total > 0
    value = 100 * nComplex / total;
end
end

function folder = stripTrailingSeparator(folder)
while numel(folder) > 1 && any(folder(end) == ['/' '\'])
    folder(end) = [];
end
end
