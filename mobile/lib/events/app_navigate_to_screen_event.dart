import 'package:sophie/models/app_screen.dart';
import 'package:sophie/services/app_events.dart';

class AppNavigateToScreenEvent extends AppEvent {
  final AppScreen screen;

  AppNavigateToScreenEvent(this.screen);
}
