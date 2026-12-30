import 'package:clock_app/alarm/data/alarm_list_filters.dart';
import 'package:clock_app/alarm/data/alarm_sort_options.dart';
import 'package:clock_app/alarm/logic/new_alarm_snackbar.dart';
import 'package:clock_app/alarm/logic/update_alarms.dart';
import 'package:clock_app/alarm/types/alarm.dart';
import 'package:clock_app/alarm/utils/next_alarm.dart';
import 'package:clock_app/alarm/widgets/alarm_card.dart';
import 'package:clock_app/alarm/widgets/alarm_description.dart';
import 'package:clock_app/alarm/widgets/alarm_time_picker.dart';
import 'package:clock_app/alarm/widgets/alarm_time_shift_dialog.dart';
import 'package:clock_app/audio/logic/ringtones.dart';
import 'package:clock_app/common/logic/customize_screen.dart';
import 'package:clock_app/common/types/file_item.dart';
import 'package:clock_app/common/types/list_filter.dart';
import 'package:clock_app/common/types/picker_result.dart';
import 'package:clock_app/common/types/time.dart';
import 'package:clock_app/common/utils/snackbar.dart';
import 'package:clock_app/common/widgets/fab.dart';
import 'package:clock_app/common/widgets/list/customize_list_item_screen.dart';
import 'package:clock_app/common/widgets/list/persistent_list_view.dart';
import 'package:clock_app/common/widgets/time_picker.dart';
import 'package:clock_app/developer/logic/logger.dart';
import 'package:clock_app/navigation/types/quick_action_controller.dart';
import 'package:clock_app/settings/data/settings_schema.dart';
import 'package:clock_app/settings/types/setting.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';


class AlarmScreen extends StatefulWidget {
  const AlarmScreen({super.key, this.actionController});

  final QuickActionController? actionController;

  @override
  State<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends State<AlarmScreen> {
  final _listController = PersistentListController<Alarm>();
  late Setting _showInstantAlarmButton;
  late Setting _showFilters;
  late Setting _showSort;
  late Setting _showNextAlarm;
  late Alarm? nextAlarm;
  bool _isShiftingAlarms = false;

  void update(value) {
    setState(() {});
    _listController.changeItems((alarms) => {}, callOnModifyList: false);
  }

  @override
  void initState() {
    super.initState();

    _showInstantAlarmButton = appSettings
        .getGroup("Developer Options")
        .getSetting("Show Instant Alarm Button");
    final filtersGroup = appSettings.getGroup("Alarm").getGroup("Filters");
    _showFilters = filtersGroup.getSetting("Show Filters");
    _showSort = filtersGroup.getSetting("Show Sort");
    _showNextAlarm = filtersGroup.getSetting("Show Next Alarm");

    // appSettings.getGroup("Accessibility").getSetting("Left Handed Mode");

    _showInstantAlarmButton.addListener(update);
    _showFilters.addListener(update);
    _showNextAlarm.addListener(update);
    _showSort.addListener(update);

    // ListenerManager.addOnChangeListener("alarms", update);

    nextAlarm = getNextAlarm();

    widget.actionController?.setAction((action) {
      if (action == "add_alarm") {
        _selectTime();
      }
    });

    // ListenerManager().addListener();
  }

  @override
  void dispose() {
    _showInstantAlarmButton.removeListener(update);
    _showFilters.removeListener(update);
    _showSort.removeListener(update);
    _showNextAlarm.removeListener(update);
    // ListenerManager.removeOnChangeListener("alarms", update);
    super.dispose();
  }

  Future<Alarm?> _openCustomizeAlarmScreen(
    Alarm alarm, {
    Future<void> Function(Alarm)? onSave,
    bool isNewAlarm = false,
  }) async {
    return openCustomizeScreen(
      context,
      CustomizeListItemScreen(
        item: alarm,
        isNewItem: isNewAlarm,
        headerBuilder: (alarmItem) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4.0),
          child: Column(
            children: [
              AlarmTimePicker(alarm: alarmItem),
              AlarmDescription(alarm: alarmItem),
            ],
          ),
        ),
      ),
      onSave: onSave,
    );
  }

  /// Edits the stored version of [alarms], as other isolates may have changed
  /// them since they were loaded, then refreshes the list.
  Future<List<Alarm>> _editAlarms(
      List<Alarm> alarms, Future<void> Function(Alarm alarm) edit) async {
    final editedAlarms =
        await editAlarms(alarms.map((alarm) => alarm.id), (alarms) async {
      for (final alarm in alarms) {
        await edit(alarm);
      }
    });
    _reloadAlarms();
    return editedAlarms;
  }

  void _reloadAlarms() {
    if (!mounted) return;
    _listController.reload();
    setState(() => nextAlarm = getNextAlarm());
  }

  /// Reloads the list if an update from another isolate replaced its items
  /// while [alarm] was being added or deleted, before the list saves itself.
  void _syncListAfterChange(Alarm alarm, {required bool isStored}) {
    final isListed =
        _listController.getItems().any((item) => item.id == alarm.id);
    if (isListed != isStored) _reloadAlarms();
  }

  Future<void> _handleCustomizeAlarm(Alarm alarm) async {
    await _openCustomizeAlarmScreen(alarm, onSave: (newAlarm) async {
      await _editAlarms([alarm], (alarm) async {
        // The alarm id changes for the new alarm, so we have to cancel the old one
        await alarm.cancel();
        alarm.copyFrom(newAlarm);
        await alarm.handleEdit(
            "_handleCustomizeAlarm(): Alarm customized by the user");
      });
      _showNextScheduleSnackBar(newAlarm);
    });
  }

  void _showNextScheduleSnackBar(Alarm alarm) {
    Future.delayed(Duration.zero).then((value) {
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      DateTime? nextScheduleDateTime = alarm.currentScheduleDateTime;
      if (nextScheduleDateTime == null) return;
      ScaffoldMessenger.of(context).showSnackBar(getThemedSnackBar(
      context,
          getNewAlarmText(context, alarm),
          fab: true,
          navBar: true));
    });
  }

  Future<void> _handleEnableChangeAlarm(Alarm alarm, bool value) async {
    if (!alarm.canBeDisabledWhenSnoozed && !value && alarm.isSnoozed) {
      showSnackBar(context,
          AppLocalizations.of(context)!.cannotDisableAlarmWhileSnoozedSnackbar,
          fab: true, navBar: true);
    } else {
      final editedAlarms = await _editAlarms(
          [alarm],
          (alarm) => alarm.setIsEnabled(value,
              "_handleEnableChangeAlarm(): Alarm enable set to $value by user"));
      editedAlarms.forEach(_showNextScheduleSnackBar);
    }
  }

  Future<void> _handleEnableChangeMultiple(
      List<Alarm> alarms, bool value) async {
    bool isAnyLocked = false;
    final editedAlarms = await _editAlarms(alarms, (alarm) async {
      if (!alarm.canBeDisabledWhenSnoozed && !value && alarm.isSnoozed) {
        isAnyLocked = true;
      } else {
        await alarm.setIsEnabled(value,
            "_handleEnableChangeMultipleAlarms(): Alarm enable set to $value by user");
      }
    });
    if (!mounted) return;
    if (isAnyLocked) {
      showSnackBar(context,
          AppLocalizations.of(context)!.cannotDisableAlarmWhileSnoozedSnackbar,
          fab: true, navBar: true);
    } else if (editedAlarms.isNotEmpty) {
      _showNextScheduleSnackBar(editedAlarms.last);
    }
  }

  Future<void> _handleShiftAlarmTimes(List<Alarm> alarms) async {
    if (_isShiftingAlarms || alarms.isEmpty) return;
    _isShiftingAlarms = true;
    final localizations = AppLocalizations.of(context)!;

    try {
      if (alarms.any((alarm) => alarm.isSnoozed)) {
        showSnackBar(context, localizations.cannotShiftSnoozedAlarms,
            fab: true, navBar: true);
        return;
      }

      final offset = await showDialog<Duration>(
        context: context,
        builder: (context) => const AlarmTimeShiftDialog(),
      );
      if (offset == null || !mounted) return;

      // Background updates may have reloaded the list while the dialog was open.
      bool isAnySnoozed = false;
      final shiftedAlarms =
          await editAlarms(alarms.map((alarm) => alarm.id), (alarms) async {
        isAnySnoozed = alarms.any((alarm) => alarm.isSnoozed);
        if (isAnySnoozed) return;
        for (final alarm in alarms) {
          await alarm.shiftTime(offset);
        }
      });
      if (shiftedAlarms.isEmpty || !mounted) return;
      showSnackBar(
          context,
          isAnySnoozed
              ? localizations.cannotShiftSnoozedAlarms
              : localizations.alarmTimesShifted(shiftedAlarms.length),
          fab: true,
          navBar: true);
    } catch (error, stackTrace) {
      logger.e('Failed to shift alarm times',
          error: error, stackTrace: stackTrace);
      if (mounted) {
        showSnackBar(context, localizations.shiftAlarmTimesFailed,
            fab: true, navBar: true);
      }
    } finally {
      _isShiftingAlarms = false;
      _reloadAlarms();
    }
  }

  void _handleDeleteAlarm(Alarm alarm) {
    _listController.deleteItem(alarm);
  }

  Future<void> _handleSkipChange(Alarm alarm, bool value) =>
      _handleSkipChangeMultiple([alarm], value);

  Future<void> _handleSkipChangeMultiple(List<Alarm> alarms, bool value) async {
    await _editAlarms(alarms, (alarm) => alarm.setShouldSkip(value));
  }

  Future<void> _handleDismissAlarm(Alarm alarm) async {
    await _editAlarms([alarm], (alarm) async {
      await alarm.cancelSnooze();
      await alarm.update("_handleDismissAlarm(): Alarm dismissed by user");
    });
  }

  void handleAddAlarmActon() {
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    _selectTime();
  }

  List<ListFilterItem<Alarm>> _getListFilterItems() {
    List<ListFilterItem<Alarm>> listFilterItems =
        _showFilters.value ? [...alarmListFilters] : [];

    if (nextAlarm != null && _showNextAlarm.value) {
      if (nextAlarm!.currentScheduleDateTime != null) {
        listFilterItems.insert(
            0,
            ListFilter<Alarm>(
              (context) => getNextAlarmText(context, nextAlarm!),
              (alarm) => alarm.id == nextAlarm!.id,
            ));
      }
    }

    return listFilterItems;
  }

  Future<void> _selectTime() async {
    final PickerResult<TimeOfDay>? timePickerResult =
        await showTimePickerDialog(
      context: context,
      initialTime: TimeOfDay.now(),
      title: AppLocalizations.of(context)!.selectTime,
      cancelText: AppLocalizations.of(context)!.cancelButton,
      confirmText: AppLocalizations.of(context)!.saveButton,
      useSimple: false,
    );

    if (timePickerResult != null) {
      Alarm alarm = Alarm.fromTimeOfDay(timePickerResult.value);
      if (timePickerResult.isCustomize) {
        await _openCustomizeAlarmScreen(alarm, onSave: (newAlarm) async {
          _listController.addItem(newAlarm);
        }, isNewAlarm: true);
      } else {
        _listController.addItem(alarm);
      }
    }
  }

  List<ListFilterCustomAction<Alarm>> _getCustomActions() {
    final shiftAction = ListFilterCustomAction<Alarm>(
      name: AppLocalizations.of(context)!.shiftAlarmTimesAction,
      icon: Icons.more_time_rounded,
      action: _handleShiftAlarmTimes,
    );
    if (!_showFilters.value) return [shiftAction];

    return [
      shiftAction,
      ListFilterCustomAction(
          name: AppLocalizations.of(context)!.enableAllFilteredAlarmsAction,
          icon: Icons.alarm_on_rounded,
          action: (alarms) {
            _handleEnableChangeMultiple(alarms, true);
          }),
      ListFilterCustomAction(
          name: AppLocalizations.of(context)!.disableAllFilteredAlarmsAction,
          icon: Icons.alarm_off_rounded,
          action: (alarms) {
            _handleEnableChangeMultiple(alarms, false);
          }),
      ListFilterCustomAction(
          name: AppLocalizations.of(context)!.skipAllFilteredAlarmsAction,
          icon: Icons.skip_next_rounded,
          action: (alarms) {
            _handleSkipChangeMultiple(alarms, true);
          }),
      ListFilterCustomAction(
          name: AppLocalizations.of(context)!.cancelSkipAllFilteredAlarmsAction,
          icon: Icons.skip_next_rounded,
          action: (alarms) {
            _handleSkipChangeMultiple(alarms, false);
          }),
      ListFilterCustomAction(
          name: AppLocalizations.of(context)!.shuffleAlarmMelodiesAction,
          icon: Icons.shuffle_rounded,
          action: (alarms) async {
            List<int> randomIndices =
                await getNRandomRingtoneIndices(alarms.length);
            await _editAlarms(alarms, (alarm) async {
              final setting = alarm.settings.getSetting("Melody")
                  as DynamicSelectSetting<FileItem>;
              setting.setIndex(context, randomIndices.removeAt(0));
            });
          }),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PersistentListView<Alarm>(
          saveTag: 'alarms',
          listController: _listController,
          itemBuilder: (alarm) => AlarmCard(
            alarm: alarm,
            onEnabledChange: (value) => _handleEnableChangeAlarm(alarm, value),
            onPressDelete: () => _handleDeleteAlarm(alarm),
            onPressDuplicate: () => _listController.duplicateItem(alarm),
            onDismiss: () => _handleDismissAlarm(alarm),
            onSkipChange: (value) => _handleSkipChange(alarm, value),
          ),
          onTapItem: (alarm, index) => _handleCustomizeAlarm(alarm),
          onAddItem: (alarm) async {
            await addAlarm(alarm, "onAddItem(): Alarm added by user",
                index: _listController.getItems().indexOf(alarm));
            _syncListAfterChange(alarm, isStored: true);
            _showNextScheduleSnackBar(alarm);
          },
          onDeleteItem: (alarm) async {
            await deleteAlarm(alarm);
            _syncListAfterChange(alarm, isStored: false);
          },
          placeholderText: AppLocalizations.of(context)!.noAlarmMessage,
          reloadOnPop: true,
          onSaveItems: (items) {
            nextAlarm = getNextAlarm();
            setState(() {});
          },
          isSelectable: true,
          // header: getNextAlarmWidget(),
          listFilters: _getListFilterItems(),
          customActions: _getCustomActions(),
          sortOptions: _showSort.value ? alarmSortOptions : [],
        ),
        FAB(
          onPressed: handleAddAlarmActon,
        ),
        if (_showInstantAlarmButton.value)
          FAB(
            onPressed: () {
              Alarm alarm = Alarm(Time.fromNow(const Duration(seconds: 5)));
              _listController.addItem(alarm);
            },
            index: 1,
            icon: Icons.alarm,
          )
      ],
    );
  }
}
