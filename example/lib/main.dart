import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:platform/platform.dart';

const LocalPlatform localPlatform = LocalPlatform();

enum ServiceStatus {
  checking('Checking service...'),
  scheduled('Scheduled and ready'),
  starting('Starting service...'),
  running('Service is running'),
  stopping('Stopping service...'),
  stopped('Service stopped'),
  failed('Service request failed');

  const ServiceStatus(this.message);

  final String message;
}

void main() {
  // Initialize port for communication between TaskHandler and UI.
  FlutterForegroundTask.initCommunicationPort();
  runApp(const ExampleApp());
}

// The callback function should always be a top-level or static function.
@pragma('vm:entry-point')
void startCallback() {
  FlutterForegroundTask.setTaskHandler(MyTaskHandler());
}

class MyTaskHandler extends TaskHandler {
  static const String incrementCountCommand = 'incrementCount';

  int _count = 0;

  void _incrementCount() {
    _count++;

    // Update notification content.
    FlutterForegroundTask.updateService(
      notificationTitle: 'Hello MyTaskHandler :)',
      notificationText: 'count: $_count',
    );

    // Send data to main isolate.
    FlutterForegroundTask.sendDataToMain(_count);
  }

  // Called when the task is started.
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    print('onStart(starter: ${starter.name})');
    _incrementCount();
  }

  // Called based on the eventAction set in ForegroundTaskOptions.
  @override
  void onRepeatEvent(DateTime timestamp) {
    _incrementCount();
  }

  // Called when the task is destroyed.
  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    print('onDestroy(isTimeout: $isTimeout)');
  }

  // Called when data is sent using `FlutterForegroundTask.sendDataToTask`.
  @override
  void onReceiveData(Object data) {
    print('onReceiveData: $data');
    if (data == incrementCountCommand) {
      _incrementCount();
    }
  }

  // Called when the notification button is pressed.
  @override
  void onNotificationButtonPressed(String id) {
    print('onNotificationButtonPressed: $id');
  }

  // Called when the notification itself is pressed.
  @override
  void onNotificationPressed() {
    print('onNotificationPressed');
  }

  // Called when the notification itself is dismissed.
  @override
  void onNotificationDismissed() {
    print('onNotificationDismissed');
  }
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      routes: {
        '/': (context) => const ExamplePage(),
        '/second': (context) => const SecondPage(),
      },
      initialRoute: '/',
    );
  }
}

class ExamplePage extends StatefulWidget {
  const ExamplePage({super.key});

  @override
  State<StatefulWidget> createState() => _ExamplePageState();
}

class _ExamplePageState extends State<ExamplePage> {
  final ValueNotifier<int> _countListenable = ValueNotifier(0);

  ServiceStatus _serviceStatus = ServiceStatus.checking;
  bool _serviceActionInProgress = false;
  bool _serviceRunning = false;

  bool get _serviceReadyToStart =>
      _serviceStatus == ServiceStatus.scheduled ||
      _serviceStatus == ServiceStatus.stopped ||
      _serviceStatus == ServiceStatus.failed;

  bool get _canStartService =>
      !_serviceActionInProgress && !_serviceRunning && _serviceReadyToStart;

  bool get _canStopService => !_serviceActionInProgress && _serviceRunning;

  Future<void> _requestPermissions() async {
    // Android 13+, you need to allow notification permission to display foreground service notification.
    //
    // iOS: If you need notification, ask for permission.
    final NotificationPermission notificationPermission =
        await FlutterForegroundTask.checkNotificationPermission();
    if (notificationPermission != NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }

    if (localPlatform.isAndroid) {
      // Android 12+, there are restrictions on starting a foreground service.
      //
      // To restart the service on device reboot or unexpected problem, you need to allow below permission.
      if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
        // This function requires `android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` permission.
        await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      }

      // Use this utility only if you provide services that require long-term survival,
      // such as exact alarm service, healthcare service, or Bluetooth communication.
      //
      // This utility requires the "android.permission.SCHEDULE_EXACT_ALARM" permission.
      // Using this permission may make app distribution difficult due to Google policy.
      if (!await FlutterForegroundTask.canScheduleExactAlarms) {
        // When you call this function, will be gone to the settings page.
        // So you need to explain to the user why set it.
        await FlutterForegroundTask.openAlarmsAndRemindersSettings();
      }
    }
  }

  Future<void> _initService() async {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'foreground_service',
        channelName: 'Foreground Service Notification',
        channelDescription:
            'This notification appears when the foreground service is running.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(5000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );

    await _refreshServiceStatus();
  }

  Future<void> _refreshServiceStatus() async {
    final bool isRunning = await FlutterForegroundTask.isRunningService;
    if (!mounted) {
      return;
    }

    setState(() {
      _serviceRunning = isRunning;
      _serviceStatus =
          isRunning ? ServiceStatus.running : ServiceStatus.scheduled;
    });
  }

  Future<ServiceRequestResult?> _startService() async {
    if (!_canStartService) {
      return null;
    }

    setState(() {
      _serviceActionInProgress = true;
      _serviceStatus = ServiceStatus.starting;
    });

    final ServiceRequestResult result;
    if (!await FlutterForegroundTask.isRunningService) {
      result = await FlutterForegroundTask.startService(
        // You can manually specify the foregroundServiceType for the service
        // to be started, as shown in the comment below.
        // serviceTypes: [
        //   ForegroundServiceTypes.dataSync,
        //   ForegroundServiceTypes.remoteMessaging,
        // ],
        serviceId: 256,
        notificationTitle: 'Foreground Service is running',
        notificationText: 'Tap to return to the app',
        notificationIcon: null,
        notificationButtons: [
          const NotificationButton(id: 'btn_hello', text: 'hello'),
        ],
        notificationInitialRoute: '/second',
        callback: startCallback,
      );
    } else {
      result = const ServiceRequestSuccess();
    }

    if (!mounted) {
      return result;
    }

    final bool isRunning = await FlutterForegroundTask.isRunningService;
    if (!mounted) {
      return result;
    }

    setState(() {
      _serviceActionInProgress = false;
      _serviceRunning = isRunning;
      _serviceStatus = result is ServiceRequestSuccess
          ? ServiceStatus.running
          : ServiceStatus.failed;
    });

    return result;
  }

  Future<ServiceRequestResult?> _stopService() async {
    if (!_canStopService) {
      return null;
    }

    setState(() {
      _serviceActionInProgress = true;
      _serviceStatus = ServiceStatus.stopping;
    });

    final ServiceRequestResult result =
        await FlutterForegroundTask.stopService();

    if (!mounted) {
      return result;
    }

    final bool isRunning = await FlutterForegroundTask.isRunningService;
    if (!mounted) {
      return result;
    }

    setState(() {
      _serviceActionInProgress = false;
      _serviceRunning = isRunning;
      _serviceStatus = result is ServiceRequestSuccess
          ? ServiceStatus.stopped
          : ServiceStatus.failed;
    });

    return result;
  }

  void _onReceiveTaskData(Object data) {
    print('onReceiveTaskData: $data');
    if (data is int) {
      _countListenable.value = data;
    }
  }

  void _incrementCount() {
    if (_serviceRunning) {
      FlutterForegroundTask.sendDataToTask(MyTaskHandler.incrementCountCommand);
    }
  }

  @override
  void initState() {
    super.initState();
    // Add a callback to receive data sent from the TaskHandler.
    FlutterForegroundTask.addTaskDataCallback(_onReceiveTaskData);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Request permissions and initialize the service.
      _requestPermissions();
      _initService();
    });
  }

  @override
  void dispose() {
    // Remove a callback to receive data sent from the TaskHandler.
    FlutterForegroundTask.removeTaskDataCallback(_onReceiveTaskData);
    _countListenable.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ** optional **
    // A widget that minimize the app without closing it when the user presses
    // the soft back button. It only works when the service is running.
    //
    // This widget must be declared above the [Scaffold] widget.
    return WithForegroundTask(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Flutter Foreground Task'),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Column(
            children: [
              _buildServiceDescription(),
              Expanded(child: _buildServiceStatusCard()),
              _buildServiceControlButtons(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServiceDescription() {
    final ThemeData theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 0.0),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Text(
          'This example starts a foreground service that keeps running in the '
          'background, updates the notification, and sends a count back to the '
          'app every 5 seconds. Use the buttons below to start or stop the '
          'service, or increment the count manually while it is running.',
          style: theme.textTheme.bodyMedium,
        ),
      ),
    );
  }

  Widget _buildCommunicationDataText() {
    return ValueListenableBuilder(
      valueListenable: _countListenable,
      builder: (context, count, _) {
        return Column(
          children: [
            Text('Count', style: Theme.of(context).textTheme.titleMedium),
            Text('$count', style: Theme.of(context).textTheme.displayMedium),
          ],
        );
      },
    );
  }

  Widget _buildServiceStatusCard() {
    final ThemeData theme = Theme.of(context);
    final Color statusColor = switch (_serviceStatus) {
      ServiceStatus.running => Colors.green,
      ServiceStatus.starting || ServiceStatus.stopping => Colors.orange,
      ServiceStatus.failed => theme.colorScheme.error,
      ServiceStatus.checking => theme.colorScheme.secondary,
      ServiceStatus.scheduled ||
      ServiceStatus.stopped =>
        theme.colorScheme.primary,
    };

    return Center(
      child: Card(
        margin: const EdgeInsets.all(16.0),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.radio_button_checked, color: statusColor, size: 48),
              const SizedBox(height: 16),
              Text(
                _serviceStatus.message,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 24),
              _buildCommunicationDataText(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServiceControlButtons() {
    buttonBuilder(String text, {VoidCallback? onPressed}) {
      return ElevatedButton(
        onPressed: onPressed,
        child: Text(text),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          buttonBuilder(
            _serviceRunning ? 'service running' : 'start service',
            onPressed: _canStartService ? _startService : null,
          ),
          buttonBuilder(
            'stop service',
            onPressed: _canStopService ? _stopService : null,
          ),
          buttonBuilder(
            'increment count',
            onPressed: _serviceRunning ? _incrementCount : null,
          ),
        ],
      ),
    );
  }
}

class SecondPage extends StatelessWidget {
  const SecondPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Second Page'),
        centerTitle: true,
      ),
      body: Center(
        child: ElevatedButton(
          onPressed: Navigator.of(context).pop,
          child: const Text('pop this page'),
        ),
      ),
    );
  }
}
