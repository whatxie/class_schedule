import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:ui';
import 'dart:convert';
import 'dart:io';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    // 初始化Hive
    await Hive.initFlutter();
    
    // 打开数据库盒子
    if (!Hive.isBoxOpen('courses')) {
      await Hive.openBox<Map>('courses');
    }
    if (!Hive.isBoxOpen('settings')) {
      await Hive.openBox('settings');
    }

    // 先创建ThemeProvider，然后等待设置加载完成
    final themeProvider = ThemeProvider();
    await themeProvider.loadSettings();

    runApp(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider(create: (_) => ScheduleProvider()),
        ],
        child: const ClassScheduleApp(),
      ),
    );
  } catch (e) {
    print('初始化错误: $e');
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text('应用初始化失败: $e'),
          ),
        ),
      ),
    );
  }
}

// 生成课程颜色的工具函数
Color getCourseColor(String courseName) {
  // 预定义的颜色列表
  final colors = [
    Colors.red,
    Colors.blue,
    Colors.green,
    Colors.orange,
    Colors.purple,
    Colors.teal,
    Colors.pink,
    Colors.indigo,
    Colors.lime,
    Colors.amber,
    Colors.cyan,
    Colors.deepOrange,
    Colors.lightBlue,
    Colors.lightGreen,
    Colors.deepPurple,
  ];
  
  // 根据课程名称的哈希值选择颜色，确保相同名称的课程颜色一致
  final hashCode = courseName.hashCode;
  final index = hashCode.abs() % colors.length;
  return colors[index];
}

// 数据模型
class Course {
  int? id;
  String name;
  String teacher;
  String location;
  int dayOfWeek;
  int startPeriod;
  int duration;
  List<int> weeks;

  Course({
    this.id,
    required this.name,
    required this.teacher,
    required this.location,
    required this.dayOfWeek,
    required this.startPeriod,
    required this.duration,
    required this.weeks,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'teacher': teacher,
      'location': location,
      'day_of_week': dayOfWeek,
      'start_period': startPeriod,
      'duration': duration,
      'weeks': weeks.join(','),
    };
  }

  factory Course.fromMap(Map<dynamic, dynamic> map) {
    List<int> weeksList = [];
    try {
      final weeksData = map['weeks'];
      if (weeksData == null) {
        // weeks字段为null，设置为空列表
        weeksList = [];
      } else if (weeksData is String) {
        if (weeksData.isEmpty) {
          // 空字符串，设置为空列表
          weeksList = [];
        } else {
          // 从字符串解析
          weeksList = weeksData.split(',').where((s) => s.trim().isNotEmpty).map((s) => int.parse(s.trim())).toList();
        }
      } else if (weeksData is List) {
        // 从列表解析（兼容不同存储格式）
        weeksList = weeksData.whereType<int>().toList();
      }
    } catch (e) {
      debugPrint('解析weeks字段失败: $e, raw data: ${map['weeks']}');
    }
    return Course(
      id: map['id'] as int?,
      name: map['name'] as String? ?? '未知课程',
      teacher: map['teacher'] as String? ?? '',
      location: map['location'] as String? ?? '',
      dayOfWeek: map['day_of_week'] as int? ?? 1,
      startPeriod: map['start_period'] as int? ?? 1,
      duration: map['duration'] as int? ?? 1,
      weeks: weeksList,
    );
  }

  Course copy({int? id}) => Course(
        id: id ?? this.id,
        name: name,
        teacher: teacher,
        location: location,
        dayOfWeek: dayOfWeek,
        startPeriod: startPeriod,
        duration: duration,
        weeks: List.from(weeks),
      );
}

// 数据库
class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static const String _boxName = 'courses';

  DatabaseHelper._init();

  Box<Map> get box => Hive.box<Map>(_boxName);

  Future<Course> insertCourse(Course course) async {
    final b = box;
    int newId = course.id ?? _generateNewId(b);
    final newCourse = course.copy(id: newId);
    await b.put(newId, newCourse.toMap());
    return newCourse;
  }

  int _generateNewId(Box<Map> b) {
    if (b.isEmpty) return 1;
    final ids = b.keys.map((k) => k as int).toList();
    return ids.reduce((a, b) => a > b ? a : b) + 1;
  }

  Future<List<Course>> getAllCourses() async {
    final b = box;
    final List<Course> courses = [];
    for (final key in b.keys) {
      final map = b.get(key);
      if (map != null) {
        courses.add(Course.fromMap(map));
      }
    }
    courses.sort((a, b) {
      if (a.dayOfWeek != b.dayOfWeek) return a.dayOfWeek.compareTo(b.dayOfWeek);
      return a.startPeriod.compareTo(b.startPeriod);
    });
    return courses;
  }

  Future<int> deleteCourse(int id) async {
    final b = box;
    if (b.containsKey(id)) {
      await b.delete(id);
      return 1;
    }
    return 0;
  }

  Future<void> updateCourse(Course course) async {
    final b = box;
    if (course.id != null && b.containsKey(course.id)) {
      await b.put(course.id!, course.toMap());
    }
  }

  Future<void> deleteAllCourses() async {
    final b = box;
    await b.clear();
  }

  Future<void> close() async {
    await box.close();
  }
}

// 设置存储
class SettingsHelper {
  static const String _boxName = 'settings';
  static const String _themeModeKey = 'theme_mode';
  static const String _seedColorKey = 'seed_color';
  static const String _periodTimesKey = 'period_times';
  static const String _periodCountsKey = 'period_counts';
  static const String _classDurationKey = 'class_duration';
  static const String _breakDurationKey = 'break_duration';
  static const String _schoolStartDateKey = 'school_start_date';
  static const String _courseBlockRoundedKey = 'course_block_rounded';

  // 不指定泛型，允许存储任意类型
  static Box get box => Hive.box(_boxName);

  static Future<void> saveThemeMode(String mode) async {
    await box.put(_themeModeKey, mode);
  }

  static String getThemeMode() {
    return box.get(_themeModeKey, defaultValue: 'system') as String;
  }

  static Future<void> saveSeedColor(int colorValue) async {
    await box.put(_seedColorKey, colorValue);
  }

  static int getSeedColor() {
    return box.get(_seedColorKey, defaultValue: 0xFF6750A4) as int;
  }

  static Future<void> savePeriodTimes(Map<int, Map<String, String>> periodTimes) async {
    await box.put(_periodTimesKey, periodTimes);
  }

  static Map<int, Map<String, String>> getPeriodTimes() {
    final times = box.get(_periodTimesKey);
    if (times == null) {
      // 默认时间设置
      return {
        1: {'start': '08:20', 'end': '09:05'},
        2: {'start': '09:10', 'end': '09:55'},
        3: {'start': '10:15', 'end': '11:00'},
        4: {'start': '11:05', 'end': '11:50'},
        5: {'start': '13:30', 'end': '14:15'},
        6: {'start': '14:20', 'end': '15:05'},
        7: {'start': '15:25', 'end': '16:10'},
        8: {'start': '16:15', 'end': '17:00'},
        9: {'start': '18:00', 'end': '18:45'},
        10: {'start': '18:50', 'end': '19:35'},
        11: {'start': '19:50', 'end': '20:35'},
        12: {'start': '20:40', 'end': '21:25'},
      };
    }
    // 安全的类型转换
    final result = <int, Map<String, String>>{};
    if (times is Map) {
      times.forEach((key, value) {
        if (key is int && value is Map) {
          final innerMap = <String, String>{};
          value.forEach((innerKey, innerValue) {
            if (innerKey is String && innerValue is String) {
              innerMap[innerKey] = innerValue;
            }
          });
          result[key] = innerMap;
        }
      });
    }
    return result;
  }

  static Future<void> savePeriodCounts(Map<String, int> periodCounts) async {
    await box.put(_periodCountsKey, periodCounts);
  }

  static Map<String, int> getPeriodCounts() {
    final counts = box.get(_periodCountsKey);
    if (counts == null) {
      // 默认节次数量
      return {
        'morning': 4,
        'afternoon': 4,
        'evening': 4,
      };
    }
    // 安全的类型转换
    final result = <String, int>{};
    if (counts is Map) {
      counts.forEach((key, value) {
        if (key is String && value is int) {
          result[key] = value;
        }
      });
    }
    return result;
  }

  static Future<void> saveClassDuration(Map<String, int> classDuration) async {
    await box.put(_classDurationKey, classDuration);
  }

  static Map<String, int> getClassDuration() {
    final duration = box.get(_classDurationKey);
    if (duration == null) {
      // 默认上课时长
      return {
        'global': 45,
        'morning': 45,
        'afternoon': 45,
        'evening': 45,
      };
    }
    // 安全的类型转换
    final result = <String, int>{};
    if (duration is Map) {
      duration.forEach((key, value) {
        if (key is String && value is int) {
          result[key] = value;
        }
      });
    }
    return result;
  }

  static Future<void> saveBreakDuration(Map<String, int> breakDuration) async {
    await box.put(_breakDurationKey, breakDuration);
  }

  static Map<String, int> getBreakDuration() {
    final duration = box.get(_breakDurationKey);
    if (duration == null) {
      // 默认课间休息时长
      return {
        'global': 5,
        'morning': 5,
        'afternoon': 5,
        'evening': 5,
      };
    }
    // 安全的类型转换
    final result = <String, int>{};
    if (duration is Map) {
      duration.forEach((key, value) {
        if (key is String && value is int) {
          result[key] = value;
        }
      });
    }
    return result;
  }

  static Future<void> saveSchoolStartDate(DateTime date) async {
    await box.put(_schoolStartDateKey, date.toIso8601String());
  }

  static DateTime? getSchoolStartDate() {
    final dateStr = box.get(_schoolStartDateKey);
    if (dateStr == null) {
      return _calculateDefaultSchoolStartDate();
    }
    try {
      return DateTime.parse(dateStr as String);
    } catch (e) {
      return _calculateDefaultSchoolStartDate();
    }
  }

  static DateTime _calculateDefaultSchoolStartDate() {
    final now = DateTime.now();
    final year = now.year;
    final month = now.month;
    
    DateTime schoolStartDate;
    
    if (month >= 2 && month <= 6) {
      schoolStartDate = _getFirstMondayOfMonth(year, 2);
    } else if (month >= 9 && month <= 12) {
      schoolStartDate = _getFirstMondayOfMonth(year, 9);
    } else {
      schoolStartDate = _getFirstMondayOfMonth(year - 1, 9);
    }
    
    return schoolStartDate;
  }

  static DateTime _getFirstMondayOfMonth(int year, int month) {
    DateTime firstDayOfMonth = DateTime(year, month, 1);
    int daysUntilMonday = (DateTime.monday - firstDayOfMonth.weekday + 7) % 7;
    return firstDayOfMonth.add(Duration(days: daysUntilMonday));
  }

  static Future<void> saveCourseBlockRounded(bool rounded) async {
    await box.put(_courseBlockRoundedKey, rounded);
  }

  static bool getCourseBlockRounded() {
    return box.get(_courseBlockRoundedKey, defaultValue: true) as bool;
  }
}

// 状态管理
class ThemeProvider extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  Color _seedColor = const Color(0xFF6750A4);
  Map<int, Map<String, String>> _periodTimes = {};
  Map<String, int> _periodCounts = {};
  Map<String, int> _classDuration = {};
  Map<String, int> _breakDuration = {};
  DateTime? _schoolStartDate;
  bool _courseBlockRounded = true;

  ThemeMode get themeMode => _themeMode;
  Color get seedColor => _seedColor;
  Map<int, Map<String, String>> get periodTimes => _periodTimes;
  Map<String, int> get periodCounts => _periodCounts;
  Map<String, int> get classDuration => _classDuration;
  Map<String, int> get breakDuration => _breakDuration;
  DateTime? get schoolStartDate => _schoolStartDate;
  bool get courseBlockRounded => _courseBlockRounded;

  Future<void> loadSettings() async {
    final modeStr = SettingsHelper.getThemeMode();
    _themeMode = _parseThemeMode(modeStr);
    final colorValue = SettingsHelper.getSeedColor();
    _seedColor = Color(colorValue);
    _periodTimes = SettingsHelper.getPeriodTimes();
    _periodCounts = SettingsHelper.getPeriodCounts();
    _classDuration = SettingsHelper.getClassDuration();
    _breakDuration = SettingsHelper.getBreakDuration();
    _schoolStartDate = SettingsHelper.getSchoolStartDate();
    _courseBlockRounded = SettingsHelper.getCourseBlockRounded();
    notifyListeners();
  }

  Future<void> setSchoolStartDate(DateTime date) async {
    _schoolStartDate = date;
    await SettingsHelper.saveSchoolStartDate(date);
    notifyListeners();
  }

  int getCurrentWeek() {
    if (_schoolStartDate == null) {
      return 1;
    }
    final now = DateTime.now();
    final daysSinceStart = now.difference(_schoolStartDate!).inDays;
    final currentWeek = (daysSinceStart ~/ 7) + 1;
    return currentWeek > 0 ? currentWeek : 1;
  }

  ThemeMode _parseThemeMode(String mode) {
    switch (mode) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    String modeStr;
    switch (mode) {
      case ThemeMode.light:
        modeStr = 'light';
        break;
      case ThemeMode.dark:
        modeStr = 'dark';
        break;
      default:
        modeStr = 'system';
    }
    await SettingsHelper.saveThemeMode(modeStr);
    notifyListeners();
  }

  Future<void> setSeedColor(Color color) async {
    _seedColor = color;
    await SettingsHelper.saveSeedColor(color.value);
    notifyListeners();
  }

  Future<void> setPeriodTimes(Map<int, Map<String, String>> periodTimes) async {
    _periodTimes = periodTimes;
    await SettingsHelper.savePeriodTimes(periodTimes);
    notifyListeners();
  }

  Future<void> updatePeriodTime(int period, String startTime, String endTime) async {
    _periodTimes[period] = {'start': startTime, 'end': endTime};
    await SettingsHelper.savePeriodTimes(_periodTimes);
    notifyListeners();
  }

  Future<void> setPeriodCounts(Map<String, int> periodCounts) async {
    _periodCounts = periodCounts;
    await SettingsHelper.savePeriodCounts(periodCounts);
    notifyListeners();
  }

  Future<void> updatePeriodCount(String group, int count) async {
    _periodCounts[group] = count;
    await SettingsHelper.savePeriodCounts(_periodCounts);
    notifyListeners();
  }

  Future<void> setClassDuration(Map<String, int> classDuration) async {
    _classDuration = classDuration;
    await SettingsHelper.saveClassDuration(classDuration);
    notifyListeners();
  }

  Future<void> updateClassDuration(String group, int duration) async {
    _classDuration[group] = duration;
    
    // 如果更新的是全局设置，同步到所有分组
    if (group == 'global') {
      _classDuration['morning'] = duration;
      _classDuration['afternoon'] = duration;
      _classDuration['evening'] = duration;
    }
    
    await SettingsHelper.saveClassDuration(_classDuration);
    notifyListeners();
  }

  Future<void> setBreakDuration(Map<String, int> breakDuration) async {
    _breakDuration = breakDuration;
    await SettingsHelper.saveBreakDuration(breakDuration);
    notifyListeners();
  }

  Future<void> setCourseBlockRounded(bool rounded) async {
    _courseBlockRounded = rounded;
    await SettingsHelper.saveCourseBlockRounded(rounded);
    notifyListeners();
  }

  Future<void> updateBreakDuration(String group, int duration) async {
    _breakDuration[group] = duration;
    
    // 如果更新的是全局设置，同步到所有分组
    if (group == 'global') {
      _breakDuration['morning'] = duration;
      _breakDuration['afternoon'] = duration;
      _breakDuration['evening'] = duration;
    }
    
    await SettingsHelper.saveBreakDuration(_breakDuration);
    notifyListeners();
  }
}

class ScheduleProvider extends ChangeNotifier {
  List<Course> _courses = [];
  bool _isLoading = true;

  List<Course> get courses => _courses;
  bool get isLoading => _isLoading;

  ScheduleProvider() {
    loadCourses();
  }

  Future<void> loadCourses() async {
    _isLoading = true;
    notifyListeners();
    try {
      _courses = await DatabaseHelper.instance.getAllCourses();
    } catch (e) {
      debugPrint('加载课程失败: $e');
      _courses = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> addCourse(Course course) async {
    await DatabaseHelper.instance.insertCourse(course);
    await loadCourses();
  }

  Future<void> removeCourse(int id) async {
    await DatabaseHelper.instance.deleteCourse(id);
    await loadCourses();
  }

  Future<void> updateCourse(Course course) async {
    await DatabaseHelper.instance.updateCourse(course);
    await loadCourses();
  }

  Future<void> deleteAllCourses() async {
    await DatabaseHelper.instance.deleteAllCourses();
    await loadCourses();
  }

  // 检测是否有重复课程
  bool hasDuplicateCourse(Course newCourse) {
    for (final course in _courses) {
      // 跳过正在编辑的课程
      if (course.id == newCourse.id) continue;
      
      // 检查是否同一天
      if (course.dayOfWeek == newCourse.dayOfWeek) {
        // 检查时间是否重叠
        bool timeOverlap = !(newCourse.startPeriod >= course.startPeriod + course.duration || 
                            newCourse.startPeriod + newCourse.duration <= course.startPeriod);
        
        // 检查周次是否有重叠
        bool weekOverlap = newCourse.weeks.any((week) => course.weeks.contains(week));
        
        if (timeOverlap && weekOverlap) {
          return true;
        }
      }
    }
    return false;
  }
}

// 周次选择组件
class WeekSelection extends StatefulWidget {
  final List<int> selectedWeeks;
  final Function(List<int>) onChanged;
  final int currentWeek;

  const WeekSelection({
    super.key,
    required this.selectedWeeks,
    required this.onChanged,
    this.currentWeek = 1,
  });

  @override
  State<WeekSelection> createState() => _WeekSelectionState();
}

class _WeekSelectionState extends State<WeekSelection> {
  late List<int> _selectedWeeks;
  final GlobalKey _gridKey = GlobalKey();
  int? _lastProcessedWeek;

  @override
  void initState() {
    super.initState();
    _selectedWeeks = List.from(widget.selectedWeeks);
  }

  @override
  void didUpdateWidget(covariant WeekSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedWeeks != oldWidget.selectedWeeks) {
      _selectedWeeks = List.from(widget.selectedWeeks);
    }
  }

  void _toggleWeek(int week) {
    setState(() {
      if (_selectedWeeks.contains(week)) {
        _selectedWeeks.remove(week);
      } else {
        _selectedWeeks.add(week);
      }
      widget.onChanged(_selectedWeeks);
    });
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    // 只有在网格已经渲染完成后才处理滑动
    if (_gridKey.currentContext != null) {
      final renderBox = _gridKey.currentContext!.findRenderObject() as RenderBox?;
      if (renderBox != null) {
        final size = renderBox.size;
        if (size.width > 0 && size.height > 0) {
          final localPosition = renderBox.globalToLocal(details.globalPosition);
          
          // 计算格子宽度和高度
          final cellWidth = size.width / 5;
          final cellHeight = size.height / 5;
          
          // 计算所在的行和列
          final col = (localPosition.dx / cellWidth).floor();
          final row = (localPosition.dy / cellHeight).floor();
          
          // 计算周次 (1-25)
          final week = row * 5 + col + 1;
          
          if (week >= 1 && week <= 25 && week != _lastProcessedWeek) {
            // 只有当周次与上一次处理的周次不同时才处理
            _lastProcessedWeek = week;
            setState(() {
              if (_selectedWeeks.contains(week)) {
                // 如果已选中，则取消选择
                _selectedWeeks.remove(week);
              } else {
                // 如果未选中，则添加选择
                _selectedWeeks.add(week);
              }
              widget.onChanged(_selectedWeeks);
            });
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('周次选择:'),
        const SizedBox(height: 8),
        Container(
          width: 300,
          height: 160,
          child: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: Container(
              child: GestureDetector(
                onPanStart: (_) => _lastProcessedWeek = null, // 滑动开始时重置
                onPanEnd: (_) => _lastProcessedWeek = null,   // 滑动结束时重置
                onPanUpdate: _handlePanUpdate,
                child: GridView.builder(
                  key: _gridKey,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 1.2,
                  ),
                  itemCount: 25,
                  itemBuilder: (context, index) {
                    final week = index + 1;
                    final isSelected = _selectedWeeks.contains(week);
                    final isCurrentWeek = week == widget.currentWeek;

                    return GestureDetector(
                      onTap: () {
                        _toggleWeek(week);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: isSelected
                              ? theme.colorScheme.primary
                              : isCurrentWeek
                                  ? theme.colorScheme.secondaryContainer
                                  : theme.colorScheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(8),
                          border: isCurrentWeek
                              ? Border.all(
                                  color: theme.colorScheme.secondary,
                                  width: 2,
                                )
                              : null,
                        ),
                        child: Center(
                          child: Text(
                            '$week',
                            style: TextStyle(
                              color: isSelected
                                  ? theme.colorScheme.onPrimary
                                  : isCurrentWeek
                                      ? theme.colorScheme.onSecondaryContainer
                                      : theme.colorScheme.onSurface,
                              fontWeight: isSelected || isCurrentWeek
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// 全局编码辅助函数
String decodeWithAutoDetection(List<int> bytes) {
  // 检查BOM (Byte Order Mark)
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
    // UTF-8 BOM
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  } else if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    // UTF-16 LE BOM
    return String.fromCharCodes(bytes.sublist(2));
  } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    // UTF-16 BE BOM
    return String.fromCharCodes(bytes.sublist(2));
  }
  
  // 尝试检测是否为有效的UTF-8编码
  bool isLikelyUtf8 = _isValidUtf8(bytes);
  
  if (isLikelyUtf8) {
    return utf8.decode(bytes, allowMalformed: true);
  } else {
    // 如果不是有效的UTF-8，尝试使用GBK解码
    try {
      return _decodeGbkSimple(bytes);
    } catch (e) {
      // 如果GBK解码失败，使用Latin-1解码
      return String.fromCharCodes(bytes);
    }
  }
}

bool _isValidUtf8(List<int> bytes) {
  int i = 0;
  while (i < bytes.length) {
    int byte = bytes[i];
    
    // 单字节字符 (0x00-0x7F)
    if (byte <= 0x7F) {
      i++;
      continue;
    }
    
    // 多字节字符
    int numBytes;
    if ((byte & 0xE0) == 0xC0) {
      numBytes = 2;
    } else if ((byte & 0xF0) == 0xE0) {
      numBytes = 3;
    } else if ((byte & 0xF8) == 0xF0) {
      numBytes = 4;
    } else {
      // 无效的UTF-8起始字节
      return false;
    }
    
    // 检查后续字节是否都是10xxxxxx格式
    for (int j = 1; j < numBytes; j++) {
      if (i + j >= bytes.length || (bytes[i + j] & 0xC0) != 0x80) {
        return false;
      }
    }
    
    i += numBytes;
  }
  return true;
}

String _decodeWithGbkMapping(List<int> bytes) {
  // 使用GBK映射表尝试解码
  StringBuffer sb = StringBuffer();
  int i = 0;
  
  while (i < bytes.length) {
    int byte = bytes[i] & 0xFF;
    
    // ASCII字符 (0x00-0x7F)
    if (byte <= 0x7F) {
      sb.writeCharCode(byte);
      i++;
      continue;
    }
    
    // 高位字节，可能是GBK编码的中文字符
    if (byte >= 0x81 && byte <= 0xFE && i + 1 < bytes.length) {
      int nextByte = bytes[i + 1] & 0xFF;
      
      // GBK编码范围：第二个字节0x40-0xFE（不包括0x7F）
      if (nextByte >= 0x40 && nextByte <= 0xFE && nextByte != 0x7F) {
        // 组合GBK编码
        int gbkCode = (byte << 8) | nextByte;
        String? char = _gbkToUnicode(gbkCode);
        if (char != null) {
          sb.write(char);
        } else {
          sb.write('?');
        }
        i += 2;
        continue;
      }
    }
    
    // 其他情况，使用替换字符
    sb.write('?');
    i++;
  }
  
  return sb.toString();
}

String _decodeGbkSimple(List<int> bytes) {
  // 简化的GBK解码：直接使用UTF-8解码并允许错误处理
  // 对于GBK编码的文件，这种方法可能会产生一些乱码，但比映射表更通用
  return utf8.decode(bytes, allowMalformed: true);
}

String? _gbkToUnicode(int gbkCode) {
  // GBK到Unicode映射表（常用字符，仅保留最常用的避免重复）
  const Map<int, String> gbkMap = {
    // 常用汉字一级
    0xD2BB: '一', 0xB6D1: '丁', 0xC9CF: '七', 0xD8A2: '万', 0xC8D5: '三',
    0xC9BE: '上', 0xCFC2: '下', 0xD0A4: '不', 0xD1EF: '与', 0xCAE4: '丐',
    0xCADA: '丑', 0xD6F3: '专', 0xD5C7: '且', 0xC7D2: '丕', 0xC8CB: '世',
    0xCACE: '丘', 0xD8D1: '丙', 0xB1FB: '业', 0xD2B5: '丛', 0xB6AB: '丝',
    0xD6F5: '丢', 0xC9D5: '两', 0xD8D4: '严', 0xD1CB: '並', 0xC3E3: '丧',
    0xCAC2: '丸', 0xCDEF: '丹', 0xD8C7: '为', 0xD6FA: '主', 0xD9DA: '泝',
    0xD4F1: '举', 0xD8DE: '乃', 0xC4CB: '久', 0xCDC2: '么', 0xD3E8: '之',
    0xD6BB: '乌', 0xCEE9: '乍', 0xD6C5: '乎', 0xC9F4: '乏', 0xD5EB: '乐',
    0xD6E8: '乒', 0xC6CB: '乓', 0xCAC8: '乔', 0xD1F3: '乖', 0xD9E4: '乘',
    0xB3CB: '乙', 0xD1A7: '九', 0xC8EF: '乞', 0xD8AE: '也', 0xD8BF: '习',
    0xD3E6: '乡', 0xCDC9: '买', 0xD6D2: '乱', 0xD7D4: '乳', 0xB3F6: '乾',
    0xB8D4: '了', 0xD4F2: '予', 0xD3D3: '争', 0xD6D9: '事', 0xC9EA: '二',
    0xCAC4: '干', 0xB8B9: '于', 0xC7F0: '亏', 0xD8BE: '互', 0xD8C4: '瓦',
    0xC5AB: '丟', 0xD6B2: '两', 0xD1E8: '严', 0xC9D9: '並', 0xD4F3: '丧',
    0xD8D6: '个', 0xD2B9: '丫', 0xD2D6: '中', 0xB3F3: '丰', 0xD6D6: '临',
    0xD8D8: '丸', 0xD5AF: '丹', 0xD6C9: '为', 0xD9E3: '主', 0xD1F8: '举',
    0xD4F8: '乃', 0xC7D7: '久', 0xCDC5: '么', 0xD8D9: '之', 0xD3B4: '乌',
    0xD1A6: '乍', 0xC9F9: '乎', 0xC5D8: '乏', 0xC5CC: '乒', 0xCAC0: '乔',
    0xC7EC: '乖', 0xD4CE: '乘', 0xD2E5: '乙', 0xC8D6: '九', 0xD8AF: '乞',
    0xB3E4: '也', 0xD3B5: '习', 0xD0E5: '乡', 0xC9EC: '买', 0xD6B8: '乱',
    0xB3A1: '乳', 0xC7F3: '乾', 0xC4C4: '了', 0xD3D4: '予', 0xD4F4: '争',
    0xC5C8: '事', 0xB5A7: '二', 0xB8C5: '干', 0xD2D9: '于', 0xC7F8: '亏',
    0xBBF0: '互', 0xCDE0: '瓦', 0xB1F8: '丙', 0xB6FE: '东', 0xC9FA: '丝',
    // 常用标点符号
    0xA1A1: '　', 0xA1A2: '、', 0xA1A3: '。', 0xA1A4: '·', 0xA1A5: '—',
    0xA1A6: '…', 0xA1A7: '‖', 0xA1A8: '〈', 0xA1A9: '〉', 0xA1AA: '《',
    0xA1AB: '》', 0xA1AC: '「', 0xA1AD: '」', 0xA1AE: '『', 0xA1AF: '』',
    0xA1B0: '〖', 0xA1B1: '〗', 0xA1B2: '【', 0xA1B3: '】', 0xA1B4: '！',
    0xA1B5: '（', 0xA1B6: '）', 0xA1B7: '，', 0xA1B8: '．', 0xA1B9: '：',
    0xA1BA: '；', 0xA1BB: '？', 0xA1BC: '．', 0xA1BD: '／', 0xA1BE: '［',
    0xA1BF: '＼', 0xA1C0: '］', 0xA1C1: '｛', 0xA1C2: '｝', 0xA1C3: '＋',
    0xA1C4: '－', 0xA1C5: '＝', 0xA1C6: '＜', 0xA1C7: '＞', 0xA1C8: '～',
    0xA1C9: '＠', 0xA1CA: '"', 0xA1CB: '＂', 0xA1CC: '＃', 0xA1CD: '￥',
    0xA1CE: '％', 0xA1CF: '＆', 0xA1D0: '｀',
  };
  
  return gbkMap[gbkCode];
}

// 主应用
class ClassScheduleApp extends StatelessWidget {
  const ClassScheduleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return MaterialApp(
          title: '课程表',
          debugShowCheckedModeBanner: false,
          themeMode: themeProvider.themeMode,
          theme: _buildLightTheme(themeProvider.seedColor),
          darkTheme: _buildDarkTheme(themeProvider.seedColor),
          home: const MainScreen(),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('zh', 'CN'), // 中文简体
          ],
        );
      },
    );
  }

  ThemeData _buildLightTheme(Color seedColor) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: Brightness.light,
      ),
      appBarTheme: const AppBarTheme(centerTitle: true, elevation: 0, backgroundColor: Colors.transparent),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        color: Colors.white,
      ),
    );
  }

  ThemeData _buildDarkTheme(Color seedColor) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: Brightness.dark,
      ),
      appBarTheme: const AppBarTheme(centerTitle: true, elevation: 0, backgroundColor: Colors.transparent),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        color: Colors.grey[800],
      ),
    );
  }
}

// 主页
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0; // Start with week view (now at index 0)

  final List<Widget> _pages = const [
    WeekViewPage(), // Week view at index 0
    DayViewPage(),  // Day view at index 1
  ];

  void _onDestinationSelected(int index) {
    if (index == 2) {
      // 样式页面
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const StyleScreen()),
      );
    } else if (index == 3) {
      // 设置页面
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      );
    } else {
      setState(() {
        _selectedIndex = index;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _onDestinationSelected,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.view_week_outlined),
            selectedIcon: Icon(Icons.view_week),
            label: '周视图',
          ),
          NavigationDestination(
            icon: Icon(Icons.view_day_outlined),
            selectedIcon: Icon(Icons.view_day),
            label: '日视图',
          ),
          NavigationDestination(
            icon: Icon(Icons.color_lens_outlined),
            selectedIcon: Icon(Icons.color_lens),
            label: '样式',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }
}

class DayViewPage extends StatefulWidget {
  const DayViewPage({super.key});

  @override
  State<DayViewPage> createState() => _DayViewPageState();
}

class _DayViewPageState extends State<DayViewPage> with SingleTickerProviderStateMixin {
  int _selectedDayIndex = DateTime.now().weekday - 1;
  late int _currentWeek;
  static const int maxWeeks = 25;
  final List<String> _weekDays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    // 初始化时获取当前周数
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    _currentWeek = themeProvider.getCurrentWeek();
    
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _fadeAnimation = CurvedAnimation(parent: _animationController, curve: Curves.easeInOut);
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _onDayChanged(int index) {
    if (_selectedDayIndex != index) {
      setState(() => _selectedDayIndex = index);
      // 重置动画控制器以确保每次切换都有动画效果
      _animationController.reset();
      _animationController.forward();
    }
  }

  void _previousWeek() {
    if (_currentWeek > 1) {
      setState(() {
        _currentWeek--;
        _animationController.reset();
        _animationController.forward();
      });
    }
  }

  void _nextWeek() {
    if (_currentWeek < maxWeeks) {
      setState(() {
        _currentWeek++;
        _animationController.reset();
        _animationController.forward();
      });
    }
  }

  Future<void> _confirmDelete(BuildContext context, Course course) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: Text('确定要删除课程 "${course.name}" 吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final provider = Provider.of<ScheduleProvider>(context, listen: false);
    await provider.removeCourse(course.id!);
  }



  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _previousWeek,
                  color: theme.colorScheme.onSurface,
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '第 $_currentWeek 周',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _nextWeek,
                  color: theme.colorScheme.onSurface,
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.import_export),
                  onPressed: () {
                    _showImportDialog(context);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () {
                    _showAddCourseDialog(context);
                  },
                ),
              ],
            ),
          ],
        ),
        backgroundColor: theme.colorScheme.surface.withOpacity(0.8),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [const Color(0xFF1a1a2e), const Color(0xFF16213e)]
                      : [const Color(0xFFf5f7fa), const Color(0xFFc3cfe2)],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
                child: Container(color: Colors.transparent),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque, // 确保整个区域都能响应手势
            onHorizontalDragEnd: (details) {
              if (details.primaryVelocity != null) {
                if (details.primaryVelocity! < -50) { // 降低阈值，使滑动更敏感
                  // 向左滑动，下一天
                  if (_selectedDayIndex < 6) {
                    _onDayChanged(_selectedDayIndex + 1);
                  } else {
                    // 周日向左滑动，切换到下一周的周一
                    _nextWeek();
                    _onDayChanged(0);
                  }
                } else if (details.primaryVelocity! > 50) { // 降低阈值，使滑动更敏感
                  // 向右滑动，上一天
                  if (_selectedDayIndex > 0) {
                    _onDayChanged(_selectedDayIndex - 1);
                  } else {
                    // 周一向右滑动，切换到上一周的周日
                    _previousWeek();
                    _onDayChanged(6);
                  }
                }
              }
            },
            child: Column(
              children: [
                SizedBox(height: kToolbarHeight + 30), // 增加高度，避免被AppBar盖住
                Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: List.generate(7, (index) {
                      final isSelected = index == _selectedDayIndex;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () => _onDayChanged(index),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected ? theme.colorScheme.primary : Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Center(
                              child: Text(
                                _weekDays[index],
                                style: TextStyle(
                                  color: isSelected ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                Expanded(
                  child: Consumer<ScheduleProvider>(
                    builder: (context, scheduleProvider, child) {
                      if (scheduleProvider.isLoading) {
                        return Center(child: CircularProgressIndicator(color: theme.colorScheme.primary));
                      }

                      final dayCourses = scheduleProvider.courses
                          .where((c) => c.dayOfWeek == _selectedDayIndex + 1 && (c.weeks.isEmpty || c.weeks.contains(_currentWeek)))
                          .toList()
                        ..sort((a, b) => a.startPeriod.compareTo(b.startPeriod));

                      if (dayCourses.isEmpty) {
                        return FadeTransition(
                          opacity: _fadeAnimation,
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceVariant.withOpacity(0.5),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(Icons.book_outlined, size: 48, color: theme.colorScheme.onSurfaceVariant),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  '今天没有课程安排',
                                  style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '好好休息一下吧！',
                                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant.withOpacity(0.7)),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      return ListView.builder(
                        key: ValueKey('day-${_selectedDayIndex}-week-$_currentWeek'),
                        itemCount: dayCourses.length,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                        itemBuilder: (context, index) {
                          final course = dayCourses[index];
                          return FadeTransition(
                            opacity: _fadeAnimation,
                            child: CourseCard(
                              course: course,
                              onEdit: () => _showEditCourseDialog(context, course),
                              onDelete: () => _confirmDelete(context, course),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddCourseDialog(BuildContext context, {Course? initialCourse}) async {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final currentWeek = themeProvider.getCurrentWeek();
    
    // Calculate total periods from settings
    final periodCounts = themeProvider.periodCounts;
    final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
    
    final nameController = TextEditingController(text: initialCourse?.name ?? '');
    final teacherController = TextEditingController(text: initialCourse?.teacher ?? '');
    final locationController = TextEditingController(text: initialCourse?.location ?? '');
    int startPeriod = initialCourse?.startPeriod ?? 1;
    int duration = initialCourse?.duration ?? 2;
    int dayOfWeek = initialCourse?.dayOfWeek ?? (_selectedDayIndex + 1);
    List<int> selectedWeeks = initialCourse?.weeks ?? [currentWeek];
    final isEditing = initialCourse != null;

    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.4),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? Colors.grey[900]?.withOpacity(0.9)
                : Colors.white.withOpacity(0.95),
            surfaceTintColor: Colors.transparent,
            title: Text(isEditing ? '编辑课程' : '新增课程'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: '课程名称', prefixIcon: Icon(Icons.book))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: teacherController,
                      decoration: const InputDecoration(labelText: '教师', prefixIcon: Icon(Icons.person))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: locationController,
                      decoration: const InputDecoration(labelText: '教室/地点', prefixIcon: Icon(Icons.location_on))),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: dayOfWeek,
                          decoration: const InputDecoration(labelText: '星期'),
                          items: List.generate(7,
                              (i) => DropdownMenuItem(value: i + 1, child: Text('周${['一', '二', '三', '四', '五', '六', '日'][i]}'))),
                          onChanged: (v) => setState(() => dayOfWeek = v!),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: startPeriod,
                          decoration: const InputDecoration(labelText: '起始节次'),
                          items: List.generate(totalPeriods, (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}'))),
                          onChanged: (v) => setState(() => startPeriod = v!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('持续节次:'),
                      Expanded(
                        child: Slider(
                          value: duration.toDouble(),
                          min: 1,
                          max: 4,
                          divisions: 3,
                          label: '$duration 节',
                          onChanged: (v) => setState(() => duration = v.toInt()),
                        ),
                      ),
                      Text('$duration 节', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Week selection
                  WeekSelection(
                    selectedWeeks: selectedWeeks,
                    onChanged: (newWeeks) {
                      setState(() {
                        selectedWeeks = newWeeks;
                      });
                    },
                    currentWeek: currentWeek,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
              FilledButton(
                onPressed: () async {
                  if (nameController.text.isEmpty || selectedWeeks.isEmpty) return;
                  
                  // 计算总节数
                  final periodCounts = themeProvider.periodCounts;
                  final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
                  
                  // 检查课程是否超出节数范围
                  if (startPeriod + duration - 1 > totalPeriods) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('课程结束节次超出总节数限制（共$totalPeriods节）')),
                    );
                    return;
                  }
                  
                  final newCourse = Course(
                    id: initialCourse?.id,
                    name: nameController.text,
                    teacher: teacherController.text,
                    location: locationController.text,
                    dayOfWeek: dayOfWeek,
                    startPeriod: startPeriod,
                    duration: duration,
                    weeks: selectedWeeks,
                  );
                  final provider = Provider.of<ScheduleProvider>(context, listen: false);
                  
                  // 检测是否有重复课程
                  if (provider.hasDuplicateCourse(newCourse)) {
                    final confirmed = await showDialog<bool>(
                      context: ctx,
                      builder: (confirmCtx) => AlertDialog(
                        title: const Text('检测到重复课程'),
                        content: const Text('同时间段已存在课程，是否继续添加？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(confirmCtx, false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(confirmCtx, true),
                            child: const Text('继续添加'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                  }
                  
                  if (isEditing) {
                    provider.updateCourse(newCourse);
                  } else {
                    provider.addCourse(newCourse);
                  }
                  Navigator.pop(ctx);
                },
                child: Text(isEditing ? '保存修改' : '保存'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEditCourseDialog(BuildContext context, Course course) {
    _showAddCourseDialog(context, initialCourse: course);
  }

  String _decodeWithAutoDetection(List<int> bytes) {
    // 检查BOM (Byte Order Mark)
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      // UTF-8 BOM
      return utf8.decode(bytes.sublist(3));
    } else if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      // UTF-16 LE BOM
      return String.fromCharCodes(bytes.sublist(2));
    } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      // UTF-16 BE BOM
      return String.fromCharCodes(bytes.sublist(2));
    }
    
    // 尝试检测是否为GBK编码（中文Windows常用）
    bool isLikelyUtf8 = _isValidUtf8(bytes);
    
    if (isLikelyUtf8) {
      return utf8.decode(bytes);
    } else {
      // 如果不是有效的UTF-8，尝试GBK解码
      try {
        // 尝试将UTF-8字节转换回字符串后再用GBK解析
        return _tryConvertEncoding(bytes);
      } catch (e) {
        // 如果所有方法都失败，使用UTF-8并替换无效字符
        return utf8.decode(bytes, allowMalformed: true);
      }
    }
  }

  bool _isValidUtf8(List<int> bytes) {
    int i = 0;
    while (i < bytes.length) {
      int byte = bytes[i];
      
      // 单字节字符 (0x00-0x7F)
      if (byte <= 0x7F) {
        i++;
        continue;
      }
      
      // 多字节字符
      int numBytes;
      if ((byte & 0xE0) == 0xC0) {
        numBytes = 2;
      } else if ((byte & 0xF0) == 0xE0) {
        numBytes = 3;
      } else if ((byte & 0xF8) == 0xF0) {
        numBytes = 4;
      } else {
        // 无效的UTF-8起始字节
        return false;
      }
      
      // 检查后续字节是否都是10xxxxxx格式
      for (int j = 1; j < numBytes; j++) {
        if (i + j >= bytes.length || (bytes[i + j] & 0xC0) != 0x80) {
          return false;
        }
      }
      
      i += numBytes;
    }
    return true;
  }

  String _tryConvertEncoding(List<int> bytes) {
    // 尝试使用Flutter支持的编码
    // 首先尝试Latin-1，它可以将任何字节序列转换成功字符串
    String latin1Str = String.fromCharCodes(bytes);
    
    // 然后尝试检测是否包含中文字符（GBK范围0x81-0xFE）
    bool hasChinese = bytes.any((b) => (b & 0xFF) > 0x80);
    
    if (hasChinese) {
      // 对于包含高位字节的字符，尝试简单的字节替换
      // 这是一个简化处理，实际应用中可以使用完整的GBK/GB2312解码器
      return _decodeWithFallback(bytes);
    }
    
    return latin1Str;
  }

  String _decodeWithFallback(List<int> bytes) {
    // 简化的回退解码：将所有字节尝试用UTF-8解码，
    // 如果失败则用Latin-1替换每个无效字节
    try {
      return utf8.decode(bytes);
    } catch (e) {
      // 逐字节处理，保留可打印字符
      StringBuffer sb = StringBuffer();
      for (int i = 0; i < bytes.length; i++) {
        int byte = bytes[i] & 0xFF;
        if (byte >= 32 && byte < 127) {
          sb.writeCharCode(byte);
        } else if (byte >= 0xA1 && byte <= 0xF7) {
          // GBK/GB2312范围，尝试组合
          if (i + 1 < bytes.length) {
            int nextByte = bytes[i + 1] & 0xFF;
            if (nextByte >= 0xA1 && nextByte <= 0xFE) {
              // 组合GBK字符
              sb.write('?');
              i++; // 跳过一个字节
            } else {
              sb.write('?');
            }
          } else {
            sb.write('?');
          }
        } else {
          sb.write('?');
        }
      }
      return sb.toString();
    }
  }

  Future<void> _showImportDialog(BuildContext context) async {
    final theme = Theme.of(context);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).brightness == Brightness.dark
            ? Colors.grey[900]?.withOpacity(0.9)
            : Colors.white.withOpacity(0.95),
        surfaceTintColor: Colors.transparent,
        title: const Text('导入课程表'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('选择导入方式:', style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.file_upload),
              title: const Text('从JSON文件导入'),
              subtitle: const Text('支持标准JSON格式的课程数据'),
              onTap: () {
                Navigator.pop(ctx);
                _importFromJson(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.file_upload),
              title: const Text('从CSV文件导入'),
              subtitle: const Text('支持逗号分隔值格式的课程数据'),
              onTap: () {
                Navigator.pop(ctx);
                _importFromCsv(context);
              },
            ),
            const SizedBox(height: 16),
            Text('导入模板:', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _downloadTemplate(context);
              },
              child: const Text('下载导入模板'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  Future<void> _importFromJson(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        allowMultiple: false,
        withData: true, // 确保在所有平台上都能获取数据
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.single;
      List<int> bytes;
      
      // 兼容不同平台的文件读取方式
      if (file.bytes != null) {
        // Web端
        bytes = file.bytes!;
      } else if (file.path != null) {
        // 移动端和桌面端
        final fileBytes = await File(file.path!).readAsBytes();
        bytes = fileBytes;
      } else {
        throw Exception('无法读取文件内容');
      }
      
      // 自动检测编码并转换为UTF-8
      String content = _decodeWithAutoDetection(bytes);
      
      final coursesData = jsonDecode(content) as List;

      final provider = Provider.of<ScheduleProvider>(context, listen: false);
      int importedCount = 0;
      int duplicateCount = 0;
      for (final data in coursesData) {
        final course = Course.fromMap(data);
        // 检测是否有重复课程
        if (provider.hasDuplicateCourse(course)) {
          duplicateCount++;
          continue; // 跳过重复的课程
        }
        await provider.addCourse(course);
        importedCount++;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('课程导入成功，导入 $importedCount 个课程，跳过 $duplicateCount 个重复课程')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败: $e')),
      );
    }
  }

  Future<void> _importFromCsv(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        allowMultiple: false,
        withData: true, // 确保在所有平台上都能获取数据
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.single;
      List<int> bytes;
      
      // 兼容不同平台的文件读取方式
      if (file.bytes != null) {
        // Web端
        bytes = file.bytes!;
      } else if (file.path != null) {
        // 移动端和桌面端
        final fileBytes = await File(file.path!).readAsBytes();
        bytes = fileBytes;
      } else {
        throw Exception('无法读取文件内容');
      }
      
      // 自动检测编码并转换为UTF-8
      String content = _decodeWithAutoDetection(bytes);
      
      final lines = content.split('\n');

      // 跳过表头
      final courses = <Course>[];
      for (int i = 1; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;

        final parts = line.split(',');
        if (parts.length < 7) continue;

        final course = Course(
          name: parts[0],
          teacher: parts[1],
          location: parts[2],
          dayOfWeek: int.parse(parts[3]),
          startPeriod: int.parse(parts[4]),
          duration: int.parse(parts[5]),
          weeks: parts[6].split('|').map(int.parse).toList(),
        );
        courses.add(course);
      }

      final provider = Provider.of<ScheduleProvider>(context, listen: false);
      int importedCount = 0;
      int duplicateCount = 0;
      for (final course in courses) {
        // 检测是否有重复课程
        if (provider.hasDuplicateCourse(course)) {
          duplicateCount++;
          continue; // 跳过重复的课程
        }
        await provider.addCourse(course);
        importedCount++;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('课程导入成功，导入 $importedCount 个课程，跳过 $duplicateCount 个重复课程')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败: $e')),
      );
    }
  }

  Future<void> _downloadTemplate(BuildContext context) async {
    // 创建模板数据
    final templateCourses = [
      Course(
        name: '高等数学',
        teacher: '张老师',
        location: '教1-101',
        dayOfWeek: 1,
        startPeriod: 1,
        duration: 2,
        weeks: [1, 2, 3, 4, 5],
      ),
      Course(
        name: '大学英语',
        teacher: '李老师',
        location: '教2-201',
        dayOfWeek: 3,
        startPeriod: 3,
        duration: 2,
        weeks: [1, 2, 3, 4, 5],
      ),
    ];

    // 生成JSON模板
    final jsonTemplate = JsonEncoder.withIndent('  ').convert(templateCourses.map((c) => c.toMap()).toList());
    
    // 生成CSV模板
    final csvTemplate = StringBuffer();
    csvTemplate.writeln('课程名称,教师,教室/地点,星期,起始节次,持续节次,周次(用|分隔)');
    for (final course in templateCourses) {
      csvTemplate.writeln('${course.name},${course.teacher},${course.location},${course.dayOfWeek},${course.startPeriod},${course.duration},${course.weeks.join('|')}');
    }

    // 生成导入说明
    final importInstructions = '''
导入说明：
1. JSON格式：支持完整的课程数据导入，包含所有字段
2. CSV格式：支持简单的课程数据导入，字段顺序：课程名称,教师,教室/地点,星期,起始节次,持续节次,周次
3. 星期：1-7，对应周一到周日
4. 起始节次：从1开始的整数
5. 持续节次：课程持续的节数
6. 周次：用|分隔的整数，如：1|2|3|4|5
''';

    // 这里简化处理，实际应用中应该使用文件下载功能
    // 由于是示例，我们只显示模板内容
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).brightness == Brightness.dark
            ? Colors.grey[900]?.withOpacity(0.9)
            : Colors.white.withOpacity(0.95),
        surfaceTintColor: Colors.transparent,
        title: const Text('导入模板'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('导入说明:', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(importInstructions),
              ),
              const SizedBox(height: 16),
              Text('JSON模板:', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(jsonTemplate),
              ),
              const SizedBox(height: 16),
              Text('CSV模板:', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(csvTemplate.toString()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

// Week View Widget
class WeekView extends StatelessWidget {
  final List<Course> courses;
  final int currentWeek;
  final List<String> weekDays = ['一', '二', '三', '四', '五', '六', '日'];

  WeekView({super.key, required this.courses, required this.currentWeek});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    return Container(
      width: double.infinity,
      child: Column(
        children: [
          // Table container
          Expanded(
            child: Column(
              children: [
                // Header row (fixed)
                _buildWeekHeader(context, theme),
                // Table content (scrollable)
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.vertical,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Container(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: _buildWeekContent(context, theme),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekHeader(BuildContext context, ThemeData theme) {
    // Get period times from ThemeProvider
    final themeProvider = Provider.of<ThemeProvider>(context);
    
    // Calculate table width based on screen size
    final double screenWidth = MediaQuery.of(context).size.width;
    const double periodColumnWidth = 40; // Width for combined period and time
    
    // Calculate table width - use full screen width without any padding
    double tableWidth = screenWidth;
    
    // Calculate cell width
    final double cellWidth = (tableWidth - periodColumnWidth) / 7;

    // Get current date information
    final schoolStartDate = themeProvider.schoolStartDate;
    
    DateTime? weekStartDate;
    if (schoolStartDate != null) {
      // Calculate week start date based on school start date and current week
      weekStartDate = schoolStartDate.add(Duration(days: (currentWeek - 1) * 7));
    } else {
      // Fallback to current system date if school start date is not set
      final now = DateTime.now();
      weekStartDate = now.subtract(Duration(days: now.weekday - 1));
    }
    
    // Calculate dates for the current week
    final List<DateTime> weekDates = [];
    for (int i = 0; i < 7; i++) {
      weekDates.add(weekStartDate!.add(Duration(days: i)));
    }
    
    final currentMonth = weekDates[0].month;
    final monthNames = ['', '1月', '2月', '3月', '4月', '5月', '6月', '7月', '8月', '9月', '10月', '11月', '12月'];

    return Container(
      width: tableWidth,
      child: Row(
        children: [
          // Period and time column header - now shows month
          Container(
            width: 40, // Width for combined period and time
            height: 50,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              border: Border(
                right: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
                bottom: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
              ),
            ),
            child: Center(
              child: Text(
                monthNames[currentMonth],
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          // Day headers with dates
          for (int day = 0; day < 7; day++)
            Container(
              width: cellWidth,
              height: 50,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                border: Border(
                  right: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
                  bottom: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    weekDays[day],
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    weekDates[day].day == 1 ? monthNames[weekDates[day].month] : '${weekDates[day].day}',
                    style: TextStyle(
                      fontWeight: (weekDates[day].day == DateTime.now().day && 
                                weekDates[day].month == DateTime.now().month && 
                                weekDates[day].year == DateTime.now().year) ||
                                weekDates[day].day == 1
                          ? FontWeight.bold : FontWeight.normal,
                      color: weekDates[day].day == DateTime.now().day && 
                              weekDates[day].month == DateTime.now().month && 
                              weekDates[day].year == DateTime.now().year 
                          ? theme.colorScheme.primary : theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWeekContent(BuildContext context, ThemeData theme) {
    // Get period times from ThemeProvider
    final themeProvider = Provider.of<ThemeProvider>(context);
    final periodTimes = themeProvider.periodTimes;
    
    // Calculate total periods from settings
    final periodCounts = themeProvider.periodCounts;
    final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
    
    // Calculate table width based on screen size
    final double screenWidth = MediaQuery.of(context).size.width;
    const double periodColumnWidth = 40; // Width for combined period and time
    
    // Calculate table width - use full screen width without any padding
    double tableWidth = screenWidth;
    
    // Calculate cell width
    final double cellWidth = (tableWidth - periodColumnWidth) / 7;

    return Container(
      width: tableWidth,
      child: Stack(
        children: [
          // Background grid
          Column(
            children: [
              for (int period = 1; period <= totalPeriods; period++)
                Row(
                  children: [
                    // Combined period number and time
                    Container(
                      width: 40, // Width for combined period and time
                      height: 60,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainer,
                        border: Border(
                          right: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.3), width: 1),
                          bottom: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.3), width: 1),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$period',
                            style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, fontSize: 10),
                            textAlign: TextAlign.center,
                          ),
                          if (periodTimes.containsKey(period))
                            Column(
                              children: [
                                Text(
                                  periodTimes[period]!['start']!,
                                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 7),
                                  textAlign: TextAlign.center,
                                ),
                                Text(
                                  periodTimes[period]!['end']!,
                                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 7),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    // Day cells
                    for (int day = 1; day <= 7; day++)
                      GestureDetector(
                        onTap: () {
                          // Check if this cell is available for adding a course
                          bool isAvailable = true;
                          for (final course in courses) {
                            if (course.dayOfWeek == day && 
                                course.startPeriod <= period && 
                                course.startPeriod + course.duration > period) {
                              isAvailable = false;
                              break;
                            }
                          }
                          if (isAvailable) {
                            _showAddCourseDialog(context, day, period);
                          }
                        },
                        child: Container(
                          width: cellWidth,
                          height: 60,
                          decoration: BoxDecoration(
                            border: Border(
                              right: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.3), width: 1),
                              bottom: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.3), width: 1),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          // Courses
          ...courses.map((course) {
            final dayIndex = course.dayOfWeek - 1;
            final top = (course.startPeriod - 1) * 60.0;
            final left = periodColumnWidth + dayIndex * cellWidth;
            final height = course.duration * 60.0;

            return Positioned(
              top: top + 2,
              left: left + 2,
              width: cellWidth - 4,
              height: height - 4,
              child: GestureDetector(
                onTap: () {
                  _showEditCourseDialog(context, course);
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: getCourseColor(course.name).withOpacity(0.8),
                    border: Border(
                      top: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
                      left: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
                      right: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
                      bottom: BorderSide(color: theme.colorScheme.outlineVariant.withOpacity(0.5), width: 1),
                    ),
                    borderRadius: themeProvider.courseBlockRounded ? BorderRadius.circular(8) : null,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                            course.name,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: getCourseColor(course.name).computeLuminance() > 0.5 ? Colors.black : Colors.white,
                              fontSize: 10,
                            ),
                            textAlign: TextAlign.center,
                            softWrap: true,
                            maxLines: 4,
                          ),
                          if (course.location.isNotEmpty)
                            Text(
                              course.location,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 9,
                                color: getCourseColor(course.name).computeLuminance() > 0.5 ? Colors.black : Colors.white,
                              ),
                              textAlign: TextAlign.center,
                              softWrap: true,
                              maxLines: 5,
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  void _showAddCourseDialog(BuildContext context, int day, int period) {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final currentWeek = themeProvider.getCurrentWeek();
    
    // Calculate total periods from settings
    final periodCounts = themeProvider.periodCounts;
    final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
    
    final nameController = TextEditingController();
    final teacherController = TextEditingController();
    final locationController = TextEditingController();
    int startPeriod = period;
    int duration = 2;
    int dayOfWeek = day;
    List<int> selectedWeeks = [currentWeek];

    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.4),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? Colors.grey[900]?.withOpacity(0.9)
                : Colors.white.withOpacity(0.95),
            surfaceTintColor: Colors.transparent,
            title: const Text('新增课程'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: '课程名称', prefixIcon: Icon(Icons.book))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: teacherController,
                      decoration: const InputDecoration(labelText: '教师', prefixIcon: Icon(Icons.person))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: locationController,
                      decoration: const InputDecoration(labelText: '教室/地点', prefixIcon: Icon(Icons.location_on))),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: dayOfWeek,
                          decoration: const InputDecoration(labelText: '星期'),
                          items: List.generate(7,
                              (i) => DropdownMenuItem(value: i + 1, child: Text('周${['一', '二', '三', '四', '五', '六', '日'][i]}'))),
                          onChanged: (v) => setState(() => dayOfWeek = v!),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: startPeriod,
                          decoration: const InputDecoration(labelText: '起始节次'),
                          items: List.generate(totalPeriods, (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}'))),
                          onChanged: (v) => setState(() => startPeriod = v!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('持续节次:'),
                      Expanded(
                        child: Slider(
                          value: duration.toDouble(),
                          min: 1,
                          max: 4,
                          divisions: 3,
                          label: '$duration 节',
                          onChanged: (v) => setState(() => duration = v.toInt()),
                        ),
                      ),
                      Text('$duration 节', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Week selection
                  WeekSelection(
                    selectedWeeks: selectedWeeks,
                    onChanged: (newWeeks) {
                      setState(() {
                        selectedWeeks = newWeeks;
                      });
                    },
                    currentWeek: currentWeek,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
              FilledButton(
                onPressed: () async {
                  if (nameController.text.isEmpty) {
                    // 课程名称为空，显示提示
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请输入课程名称')),
                    );
                    return;
                  }
                  if (selectedWeeks.isEmpty) {
                    // 没有选择周次，显示提示
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请至少选择一个周次')),
                    );
                    return;
                  }
                  
                  // 计算总节数
                  final periodCounts = themeProvider.periodCounts;
                  final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
                  
                  // 检查课程是否超出节数范围
                  if (startPeriod + duration - 1 > totalPeriods) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('课程结束节次超出总节数限制（共$totalPeriods节）')),
                    );
                    return;
                  }
                  
                  final newCourse = Course(
                    name: nameController.text,
                    teacher: teacherController.text,
                    location: locationController.text,
                    dayOfWeek: dayOfWeek,
                    startPeriod: startPeriod,
                    duration: duration,
                    weeks: selectedWeeks,
                  );
                  final provider = Provider.of<ScheduleProvider>(context, listen: false);
                  
                  // 检测是否有重复课程
                  if (provider.hasDuplicateCourse(newCourse)) {
                    final confirmed = await showDialog<bool>(
                      context: ctx,
                      builder: (confirmCtx) => AlertDialog(
                        title: const Text('检测到重复课程'),
                        content: const Text('同时间段已存在课程，是否继续添加？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(confirmCtx, false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(confirmCtx, true),
                            child: const Text('继续添加'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true) {
                      return;
                    }
                  }
                  
                  try {
                    await provider.addCourse(newCourse);
                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                    }
                  } catch (e) {
                    debugPrint('保存课程时出错: $e');
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('保存失败: $e')),
                      );
                    }
                  }
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEditCourseDialog(BuildContext context, Course course) {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final currentWeek = themeProvider.getCurrentWeek();
    
    // Calculate total periods from settings
    final periodCounts = themeProvider.periodCounts;
    final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
    
    final nameController = TextEditingController(text: course.name);
    final teacherController = TextEditingController(text: course.teacher);
    final locationController = TextEditingController(text: course.location);
    int startPeriod = course.startPeriod;
    int duration = course.duration;
    int dayOfWeek = course.dayOfWeek;
    List<int> selectedWeeks = course.weeks;

    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.4),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? Colors.grey[900]?.withOpacity(0.9)
                : Colors.white.withOpacity(0.95),
            surfaceTintColor: Colors.transparent,
            title: const Text('编辑课程'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: '课程名称', prefixIcon: Icon(Icons.book))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: teacherController,
                      decoration: const InputDecoration(labelText: '教师', prefixIcon: Icon(Icons.person))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: locationController,
                      decoration: const InputDecoration(labelText: '教室/地点', prefixIcon: Icon(Icons.location_on))),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: dayOfWeek,
                          decoration: const InputDecoration(labelText: '星期'),
                          items: List.generate(7,
                              (i) => DropdownMenuItem(value: i + 1, child: Text('周${['一', '二', '三', '四', '五', '六', '日'][i]}'))),
                          onChanged: (v) => setState(() => dayOfWeek = v!),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: startPeriod,
                          decoration: const InputDecoration(labelText: '起始节次'),
                          items: List.generate(totalPeriods, (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}'))),
                          onChanged: (v) => setState(() => startPeriod = v!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('持续节次:'),
                      Expanded(
                        child: Slider(
                          value: duration.toDouble(),
                          min: 1,
                          max: 4,
                          divisions: 3,
                          label: '$duration 节',
                          onChanged: (v) => setState(() => duration = v.toInt()),
                        ),
                      ),
                      Text('$duration 节', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Week selection
                  WeekSelection(
                    selectedWeeks: selectedWeeks,
                    onChanged: (newWeeks) {
                      setState(() {
                        selectedWeeks = newWeeks;
                      });
                    },
                    currentWeek: currentWeek,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
              FilledButton(
                onPressed: () async {
                  if (nameController.text.isEmpty || selectedWeeks.isEmpty) return;
                  
                  // 计算总节数
                  final periodCounts = themeProvider.periodCounts;
                  final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
                  
                  // 检查课程是否超出节数范围
                  if (startPeriod + duration - 1 > totalPeriods) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('课程结束节次超出总节数限制（共$totalPeriods节）')),
                    );
                    return;
                  }
                  
                  final updatedCourse = Course(
                    id: course.id,
                    name: nameController.text,
                    teacher: teacherController.text,
                    location: locationController.text,
                    dayOfWeek: dayOfWeek,
                    startPeriod: startPeriod,
                    duration: duration,
                    weeks: selectedWeeks,
                  );
                  final provider = Provider.of<ScheduleProvider>(context, listen: false);
                  
                  // 检测是否有重复课程
                  if (provider.hasDuplicateCourse(updatedCourse)) {
                    final confirmed = await showDialog<bool>(
                      context: ctx,
                      builder: (confirmCtx) => AlertDialog(
                        title: const Text('检测到重复课程'),
                        content: const Text('同时间段已存在课程，是否继续修改？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(confirmCtx, false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(confirmCtx, true),
                            child: const Text('继续修改'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                  }
                  
                  provider.updateCourse(updatedCourse);
                  Navigator.pop(ctx);
                },
                child: const Text('保存修改'),
              ),
              FilledButton(
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (confirmCtx) => AlertDialog(
                      title: const Text('确认删除'),
                      content: Text('确定要删除课程 "${course.name}" 吗？'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(confirmCtx, false),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(confirmCtx, true),
                          child: const Text('删除'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                  
                  final provider = Provider.of<ScheduleProvider>(context, listen: false);
                  await provider.removeCourse(course.id!);
                  Navigator.pop(ctx);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                child: const Text('删除课程'),
              ),
            ],
          );
        },
      ),
    );
  }
}

// Week View Page
class WeekViewPage extends StatefulWidget {
  const WeekViewPage({super.key});

  @override
  State<WeekViewPage> createState() => _WeekViewPageState();
}

class _WeekViewPageState extends State<WeekViewPage> with SingleTickerProviderStateMixin {
  late int _currentWeek;
  static const int maxWeeks = 25;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    // 初始化时获取当前周数
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    _currentWeek = themeProvider.getCurrentWeek();
    
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _fadeAnimation = CurvedAnimation(parent: _animationController, curve: Curves.easeInOut);
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _previousWeek() {
    if (_currentWeek > 1) {
      setState(() {
        _currentWeek--;
        _animationController.reset();
        _animationController.forward();
      });
    }
  }

  void _nextWeek() {
    if (_currentWeek < maxWeeks) {
      setState(() {
        _currentWeek++;
        _animationController.reset();
        _animationController.forward();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: _previousWeek,
                  color: theme.colorScheme.onSurface,
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '第 $_currentWeek 周',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _nextWeek,
                  color: theme.colorScheme.onSurface,
                ),
              ],
            ),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.import_export),
                  onPressed: () {
                    _showImportDialog(context);
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () {
                    _showAddCourseDialog(context);
                  },
                ),
              ],
            ),
          ],
        ),
        backgroundColor: theme.colorScheme.surface.withOpacity(0.8),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [const Color(0xFF1a1a2e), const Color(0xFF16213e)]
                      : [const Color(0xFFf5f7fa), const Color(0xFFc3cfe2)],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
                child: Container(color: Colors.transparent),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque, // 确保整个区域都能响应手势
            onHorizontalDragEnd: (details) {
              if (details.primaryVelocity != null) {
                if (details.primaryVelocity! < -50) { // 降低阈值，使滑动更敏感
                  // 向左滑动，下一周
                  _nextWeek();
                } else if (details.primaryVelocity! > 50) { // 降低阈值，使滑动更敏感
                  // 向右滑动，上一周
                  _previousWeek();
                }
              }
            },
            child: Column(
              children: [
                SizedBox(height: 0),
                Expanded(
                  child: Consumer<ScheduleProvider>(
                    builder: (context, scheduleProvider, child) {
                      if (scheduleProvider.isLoading) {
                        return Center(child: CircularProgressIndicator(color: theme.colorScheme.primary));
                      }

                      // Filter courses by current week
                      final filteredCourses = scheduleProvider.courses.where((course) {
                        // 检查课程的weeks列表是否包含当前周，或者weeks列表为空（表示所有周）
                        return course.weeks.isEmpty || course.weeks.contains(_currentWeek);
                      }).toList();

                      return FadeTransition(
                        opacity: _fadeAnimation,
                        child: WeekView(courses: filteredCourses, currentWeek: _currentWeek),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showAddCourseDialog(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final currentWeek = themeProvider.getCurrentWeek();
    
    // Calculate total periods from settings
    final periodCounts = themeProvider.periodCounts;
    final totalPeriods = periodCounts['morning']! + periodCounts['afternoon']! + periodCounts['evening']!;
    
    final nameController = TextEditingController();
    final teacherController = TextEditingController();
    final locationController = TextEditingController();
    int startPeriod = 1;
    int duration = 2;
    int dayOfWeek = 1;
    List<int> selectedWeeks = [currentWeek];

    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.4),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? Colors.grey[900]?.withOpacity(0.9)
                : Colors.white.withOpacity(0.95),
            surfaceTintColor: Colors.transparent,
            title: const Text('新增课程'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: '课程名称', prefixIcon: Icon(Icons.book))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: teacherController,
                      decoration: const InputDecoration(labelText: '教师', prefixIcon: Icon(Icons.person))),
                  const SizedBox(height: 12),
                  TextField(
                      controller: locationController,
                      decoration: const InputDecoration(labelText: '教室/地点', prefixIcon: Icon(Icons.location_on))),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: dayOfWeek,
                          decoration: const InputDecoration(labelText: '星期'),
                          items: List.generate(7,
                              (i) => DropdownMenuItem(value: i + 1, child: Text('周${['一', '二', '三', '四', '五', '六', '日'][i]}'))),
                          onChanged: (v) => setState(() => dayOfWeek = v!),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: startPeriod,
                          decoration: const InputDecoration(labelText: '起始节次'),
                          items: List.generate(totalPeriods, (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}'))),
                          onChanged: (v) => setState(() => startPeriod = v!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Text('持续节次:'),
                      Expanded(
                        child: Slider(
                          value: duration.toDouble(),
                          min: 1,
                          max: 4,
                          divisions: 3,
                          label: '$duration 节',
                          onChanged: (v) => setState(() => duration = v.toInt()),
                        ),
                      ),
                      Text('$duration 节', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Week selection
                  WeekSelection(
                    selectedWeeks: selectedWeeks,
                    onChanged: (newWeeks) {
                      setState(() {
                        selectedWeeks = newWeeks;
                      });
                    },
                    currentWeek: currentWeek,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
              FilledButton(
                onPressed: () async {
                  if (nameController.text.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请输入课程名称')),
                    );
                    return;
                  }
                  if (selectedWeeks.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请至少选择一个周次')),
                    );
                    return;
                  }
                  final newCourse = Course(
                    name: nameController.text,
                    teacher: teacherController.text,
                    location: locationController.text,
                    dayOfWeek: dayOfWeek,
                    startPeriod: startPeriod,
                    duration: duration,
                    weeks: selectedWeeks,
                  );
                  final provider = Provider.of<ScheduleProvider>(context, listen: false);
                  
                  // 检测是否有重复课程
                  if (provider.hasDuplicateCourse(newCourse)) {
                    final confirmed = await showDialog<bool>(
                      context: ctx,
                      builder: (confirmCtx) => AlertDialog(
                        title: const Text('检测到重复课程'),
                        content: const Text('同时间段已存在课程，是否继续添加？'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(confirmCtx, false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(confirmCtx, true),
                            child: const Text('继续添加'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true) {
                      return;
                    }
                  }
                  
                  try {
                    await provider.addCourse(newCourse);
                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                    }
                  } catch (e) {
                    debugPrint('保存课程时出错: $e');
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('保存失败: $e')),
                      );
                    }
                  }
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showImportDialog(BuildContext context) async {
    final theme = Theme.of(context);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).brightness == Brightness.dark
            ? Colors.grey[900]?.withOpacity(0.9)
            : Colors.white.withOpacity(0.95),
        surfaceTintColor: Colors.transparent,
        title: const Text('导入课程表'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('选择导入方式:', style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.file_upload),
              title: const Text('从JSON文件导入'),
              subtitle: const Text('支持标准JSON格式的课程数据'),
              onTap: () {
                Navigator.pop(ctx);
                _importFromJson(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.file_upload),
              title: const Text('从CSV文件导入'),
              subtitle: const Text('支持逗号分隔值格式的课程数据'),
              onTap: () {
                Navigator.pop(ctx);
                _importFromCsv(context);
              },
            ),
            const SizedBox(height: 16),
            Text('导入模板:', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _downloadTemplate(context);
              },
              child: const Text('下载导入模板'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  Future<void> _importFromJson(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        allowMultiple: false,
        withData: true, // 确保在所有平台上都能获取数据
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.single;
      List<int> bytes;
      
      // 兼容不同平台的文件读取方式
      if (file.bytes != null) {
        // Web端
        bytes = file.bytes!;
      } else if (file.path != null) {
        // 移动端和桌面端
        final fileBytes = await File(file.path!).readAsBytes();
        bytes = fileBytes;
      } else {
        throw Exception('无法读取文件内容');
      }
      
      // 自动检测编码并转换为UTF-8
      String content = decodeWithAutoDetection(bytes);
      
      final coursesData = jsonDecode(content) as List;

      final provider = Provider.of<ScheduleProvider>(context, listen: false);
      int importedCount = 0;
      int duplicateCount = 0;
      int errorCount = 0;
      for (final data in coursesData) {
        try {
          final course = Course.fromMap(data);
          // 检测是否有重复课程
          if (provider.hasDuplicateCourse(course)) {
            duplicateCount++;
            continue; // 跳过重复的课程
          }
          await provider.addCourse(course);
          importedCount++;
        } catch (e) {
          debugPrint('解析或添加课程失败: $e');
          errorCount++;
        }
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('课程导入完成，导入 $importedCount 个课程，跳过 $duplicateCount 个重复课程，$errorCount 个课程导入失败')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败: $e')),
      );
    }
  }

  Future<void> _importFromCsv(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        allowMultiple: false,
        withData: true, // 确保在所有平台上都能获取数据
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.single;
      List<int> bytes;
      
      // 兼容不同平台的文件读取方式
      if (file.bytes != null) {
        // Web端
        bytes = file.bytes!;
      } else if (file.path != null) {
        // 移动端和桌面端
        final fileBytes = await File(file.path!).readAsBytes();
        bytes = fileBytes;
      } else {
        throw Exception('无法读取文件内容');
      }
      
      // 自动检测编码并转换为UTF-8
      String content = decodeWithAutoDetection(bytes);
      
      final lines = content.split('\n');

      // 跳过表头
      final courses = <Course>[];
      for (int i = 1; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;

        final parts = line.split(',');
        if (parts.length < 7) continue;

        try {
          final course = Course(
            name: parts[0],
            teacher: parts[1],
            location: parts[2],
            dayOfWeek: int.parse(parts[3]),
            startPeriod: int.parse(parts[4]),
            duration: int.parse(parts[5]),
            weeks: parts[6].split('|').where((s) => s.trim().isNotEmpty).map((s) => int.parse(s.trim())).toList(),
          );
          courses.add(course);
        } catch (e) {
          debugPrint('解析课程失败: $e, 行内容: $line');
          continue;
        }
      }

      final provider = Provider.of<ScheduleProvider>(context, listen: false);
      int importedCount = 0;
      int duplicateCount = 0;
      int errorCount = 0;
      for (final course in courses) {
        try {
          // 检测是否有重复课程
          if (provider.hasDuplicateCourse(course)) {
            duplicateCount++;
            continue; // 跳过重复的课程
          }
          await provider.addCourse(course);
          importedCount++;
        } catch (e) {
          debugPrint('添加课程失败: $e');
          errorCount++;
        }
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('课程导入完成，导入 $importedCount 个课程，跳过 $duplicateCount 个重复课程，$errorCount 个课程导入失败')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败: $e')),
      );
    }
  }

  Future<void> _downloadTemplate(BuildContext context) async {
    // 创建模板数据
    final templateCourses = [
      Course(
        name: '高等数学',
        teacher: '张老师',
        location: '教1-101',
        dayOfWeek: 1,
        startPeriod: 1,
        duration: 2,
        weeks: [1, 2, 3, 4, 5],
      ),
      Course(
        name: '大学英语',
        teacher: '李老师',
        location: '教2-201',
        dayOfWeek: 3,
        startPeriod: 3,
        duration: 2,
        weeks: [1, 2, 3, 4, 5],
      ),
    ];

    // 生成JSON模板
    final jsonTemplate = JsonEncoder.withIndent('  ').convert(templateCourses.map((c) => c.toMap()).toList());
    
    // 生成CSV模板
    final csvTemplate = StringBuffer();
    csvTemplate.writeln('课程名称,教师,教室/地点,星期,起始节次,持续节次,周次(用|分隔)');
    for (final course in templateCourses) {
      csvTemplate.writeln('${course.name},${course.teacher},${course.location},${course.dayOfWeek},${course.startPeriod},${course.duration},${course.weeks.join('|')}');
    }

    // 生成导入说明
    final importInstructions = '''
导入说明：
1. JSON格式：支持完整的课程数据导入，包含所有字段
2. CSV格式：支持简单的课程数据导入，字段顺序：课程名称,教师,教室/地点,星期,起始节次,持续节次,周次
3. 星期：1-7，对应周一到周日
4. 起始节次：从1开始的整数
5. 持续节次：课程持续的节数
6. 周次：用|分隔的整数，如：1|2|3|4|5
''';

    // 这里简化处理，实际应用中应该使用文件下载功能
    // 由于是示例，我们只显示模板内容
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).brightness == Brightness.dark
            ? Colors.grey[900]?.withOpacity(0.9)
            : Colors.white.withOpacity(0.95),
        surfaceTintColor: Colors.transparent,
        title: const Text('导入模板'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('导入说明:', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(importInstructions),
              ),
              const SizedBox(height: 16),
              Text('JSON模板:', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(jsonTemplate),
              ),
              const SizedBox(height: 16),
              Text('CSV模板:', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(csvTemplate.toString()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

// 设置页面
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('设置'),
        backgroundColor: theme.colorScheme.surface.withOpacity(0.8),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [const Color(0xFF1a1a2e), const Color(0xFF16213e)]
                      : [const Color(0xFFf5f7fa), const Color(0xFFc3cfe2)],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
                child: Container(color: Colors.transparent),
              ),
            ),
          ),
          ListView(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 20, 16, 20),
            children: [
              _buildSchoolStartDateSection(context),
              const SizedBox(height: 24),
              _buildPeriodTimeSection(context),
              const SizedBox(height: 24),
              _buildCourseManagementSection(context),
              const SizedBox(height: 24),
              _buildAboutSection(context),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodTimeSection(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('时间设置', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Center(
              child: FilledButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const PeriodTimeSettingPage()),
                  );
                },
                child: const Text('进入时间设置'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSchoolStartDateSection(BuildContext context) {
    final provider = Provider.of<ThemeProvider>(context);
    final theme = Theme.of(context);
    final schoolStartDate = provider.schoolStartDate;

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('开学日期设置', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.calendar_today),
              title: const Text('开学日期'),
              subtitle: Text(schoolStartDate != null 
                  ? '${schoolStartDate.year}年${schoolStartDate.month}月${schoolStartDate.day}日'
                  : '未设置'),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: schoolStartDate ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2030),
                );
                if (picked != null) {
                  provider.setSchoolStartDate(picked);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCourseManagementSection(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('课程管理', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.delete_sweep, color: Colors.red),
              title: const Text('删除全部课程'),
              subtitle: const Text('删除所有课程信息，此操作不可恢复'),
              onTap: () => _confirmDeleteAllCourses(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDeleteAllCourses(BuildContext context) async {
    // 第一次确认
    final firstConfirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: const Text('确定要删除所有课程吗？此操作不可恢复！'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    
    if (firstConfirm != true) return;
    
    // 第二次确认
    final secondConfirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('再次确认'),
        content: const Text('您确定要删除所有课程吗？此操作不可恢复！\n\n请再次确认。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('确认删除所有课程'),
          ),
        ],
      ),
    );
    
    if (secondConfirm != true) return;
    
    // 执行删除操作
    try {
      final provider = Provider.of<ScheduleProvider>(context, listen: false);
      await provider.deleteAllCourses();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('所有课程已删除')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败: $e')),
      );
    }
  }

  Widget _buildAboutSection(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('关于', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('时光课代表'),
              subtitle: const Text('版本 1.0.0'),
              onTap: () {
                showAboutDialog(
                  context: context,
                  applicationName: '时光课代表',
                  applicationVersion: '1.0.0',
                  applicationIcon: const Icon(Icons.school, size: 48),
                  children: const [
                    Text('一款简洁优雅的课程管理应用。'),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// 样式页面
class StyleScreen extends StatelessWidget {
  const StyleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('样式'),
        backgroundColor: theme.colorScheme.surface.withOpacity(0.8),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [const Color(0xFF1a1a2e), const Color(0xFF16213e)]
                      : [const Color(0xFFf5f7fa), const Color(0xFFc3cfe2)],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
                child: Container(color: Colors.transparent),
              ),
            ),
          ),
          ListView(
            padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 20, 16, 20),
            children: [
              _buildThemeModeSection(context),
              const SizedBox(height: 24),
              _buildColorSection(context),
              const SizedBox(height: 24),
              _buildCourseBlockSection(context),
              const SizedBox(height: 40),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildThemeModeSection(BuildContext context) {
    final provider = Provider.of<ThemeProvider>(context);
    final theme = Theme.of(context);

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('主题模式', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            RadioListTile<ThemeMode>(
              title: const Text('浅色'),
              value: ThemeMode.light,
              groupValue: provider.themeMode,
              onChanged: (value) => provider.setThemeMode(value!),
            ),
            RadioListTile<ThemeMode>(
              title: const Text('暗色'),
              value: ThemeMode.dark,
              groupValue: provider.themeMode,
              onChanged: (value) => provider.setThemeMode(value!),
            ),
            RadioListTile<ThemeMode>(
              title: const Text('跟随系统'),
              value: ThemeMode.system,
              groupValue: provider.themeMode,
              onChanged: (value) => provider.setThemeMode(value!),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildColorSection(BuildContext context) {
    final provider = Provider.of<ThemeProvider>(context);
    final theme = Theme.of(context);
    final colors = [
      Colors.purple,
      Colors.blue,
      Colors.teal,
      Colors.orange,
      Colors.red,
      Colors.pink,
    ];

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('环境颜色', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: colors.map((color) {
                final isSelected = provider.seedColor.value == color.value;
                return GestureDetector(
                  onTap: () => provider.setSeedColor(color),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: isSelected ? Border.all(color: theme.colorScheme.onSurface, width: 3) : null,
                    ),
                    child: isSelected ? const Icon(Icons.check, color: Colors.white) : null,
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCourseBlockSection(BuildContext context) {
    final provider = Provider.of<ThemeProvider>(context);
    final theme = Theme.of(context);

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('课程块样式', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('圆角课程块'),
                Switch(
                  value: provider.courseBlockRounded,
                  onChanged: (value) => provider.setCourseBlockRounded(value),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// 时间设置页面
class PeriodTimeSettingPage extends StatefulWidget {
  const PeriodTimeSettingPage({super.key});

  @override
  State<PeriodTimeSettingPage> createState() => _PeriodTimeSettingPageState();
}

class _PeriodTimeSettingPageState extends State<PeriodTimeSettingPage> {
  // 分组信息
  final List<Map<String, dynamic>> _groups = [
    {'key': 'morning', 'name': '上午', 'icon': Icons.sunny, 'color': Colors.amber},
    {'key': 'afternoon', 'name': '下午', 'icon': Icons.wb_cloudy, 'color': Colors.blue},
    {'key': 'evening', 'name': '晚上', 'icon': Icons.nights_stay, 'color': Colors.indigo},
  ];

  // 折叠状态
  final Map<String, bool> _expanded = {
    'morning': true,
    'afternoon': true,
    'evening': true,
  };

  // 计算下一节课的时间
  Map<String, String> calculateNextPeriodTime(String currentStartTime, String currentEndTime, int breakDuration, int classDuration) {
    try {
      // 解析当前结束时间
      final endParts = currentEndTime.split(':');
      int endHours = int.parse(endParts[0]);
      int endMinutes = int.parse(endParts[1]);

      // 添加课间休息时长
      endMinutes += breakDuration;
      endHours += endMinutes ~/ 60;
      endMinutes %= 60;

      // 计算下一节课开始时间
      String nextStart = '${endHours.toString().padLeft(2, '0')}:${endMinutes.toString().padLeft(2, '0')}';

      // 计算下一节课结束时间
      endMinutes += classDuration;
      endHours += endMinutes ~/ 60;
      endMinutes %= 60;

      String nextEnd = '${endHours.toString().padLeft(2, '0')}:${endMinutes.toString().padLeft(2, '0')}';

      return {'start': nextStart, 'end': nextEnd};
    } catch (e) {
      return {'start': '00:00', 'end': '00:00'};
    }
  }

  // 解析时间字符串为分钟数
  int parseTimeToMinutes(String time) {
    try {
      final parts = time.split(':');
      int hours = int.parse(parts[0]);
      int minutes = int.parse(parts[1]);
      return hours * 60 + minutes;
    } catch (e) {
      return 0;
    }
  }

  // 将分钟数转换为时间字符串
  String formatMinutesToTime(int minutes) {
    int hours = minutes ~/ 60;
    int mins = minutes % 60;
    return '${hours.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}';
  }

  // 重置分组时间
  void resetGroupTimes(BuildContext context, String group, int startPeriod) {
    final provider = Provider.of<ThemeProvider>(context, listen: false);
    final periodCounts = provider.periodCounts;
    final classDuration = provider.classDuration[group] ?? provider.classDuration['global'] ?? 45;
    final breakDuration = provider.breakDuration[group] ?? provider.breakDuration['global'] ?? 5;
    
    int count = periodCounts[group] ?? 0;
    Map<int, Map<String, String>> updatedTimes = Map.from(provider.periodTimes);

    // 设置默认开始时间
    String startTime;
    switch (group) {
      case 'morning':
        startTime = '08:20';
        break;
      case 'afternoon':
        startTime = '13:30';
        break;
      case 'evening':
        startTime = '18:00';
        break;
      default:
        startTime = '08:00';
    }

    // 计算每节课的时间
    for (int i = 0; i < count; i++) {
      int period = startPeriod + i;
      int startMinutes = parseTimeToMinutes(startTime);
      int endMinutes = startMinutes + classDuration;
      String endTime = formatMinutesToTime(endMinutes);
      
      updatedTimes[period] = {'start': startTime, 'end': endTime};
      
      // 计算下一节课开始时间
      startMinutes = endMinutes + breakDuration;
      startTime = formatMinutesToTime(startMinutes);
    }

    provider.setPeriodTimes(updatedTimes);
  }

  // 更新分组后续课程时间
  void updateGroupSubsequentTimes(BuildContext context, String group, int currentPeriod, String newStartTime, int startPeriod) {
    final provider = Provider.of<ThemeProvider>(context, listen: false);
    final periodCounts = provider.periodCounts;
    final classDuration = provider.classDuration[group] ?? provider.classDuration['global'] ?? 45;
    final breakDuration = provider.breakDuration[group] ?? provider.breakDuration['global'] ?? 5;
    
    int count = periodCounts[group] ?? 0;
    Map<int, Map<String, String>> updatedTimes = Map.from(provider.periodTimes);

    // 计算当前课程结束时间
    int startMinutes = parseTimeToMinutes(newStartTime);
    int endMinutes = startMinutes + classDuration;
    String endTime = formatMinutesToTime(endMinutes);
    updatedTimes[currentPeriod] = {'start': newStartTime, 'end': endTime};

    // 更新后续课程时间
    String nextStartTime = endTime;
    for (int i = currentPeriod + 1; i < startPeriod + count; i++) {
      startMinutes = parseTimeToMinutes(nextStartTime) + breakDuration;
      endMinutes = startMinutes + classDuration;
      String periodStart = formatMinutesToTime(startMinutes);
      String periodEnd = formatMinutesToTime(endMinutes);
      updatedTimes[i] = {'start': periodStart, 'end': periodEnd};
      nextStartTime = periodEnd;
    }

    provider.setPeriodTimes(updatedTimes);
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<ThemeProvider>(context);
    final theme = Theme.of(context);
    final periodTimes = provider.periodTimes;
    final periodCounts = provider.periodCounts;
    final classDuration = provider.classDuration;
    final breakDuration = provider.breakDuration;

    return Scaffold(
      appBar: AppBar(
        title: const Text('时间设置'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
            },
            child: const Text('保存'),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 快速切换按钮
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  // 切换为默认时间表
                  final defaultTimes = {
                    1: {'start': '08:20', 'end': '09:05'},
                    2: {'start': '09:10', 'end': '09:55'},
                    3: {'start': '10:15', 'end': '11:00'},
                    4: {'start': '11:05', 'end': '11:50'},
                    5: {'start': '13:30', 'end': '14:15'},
                    6: {'start': '14:20', 'end': '15:05'},
                    7: {'start': '15:25', 'end': '16:10'},
                    8: {'start': '16:15', 'end': '17:00'},
                    9: {'start': '18:00', 'end': '18:45'},
                    10: {'start': '18:50', 'end': '19:35'},
                  };
                  provider.setPeriodTimes(defaultTimes);
                  
                  // 重置节次数量
                  final defaultCounts = {
                    'morning': 4,
                    'afternoon': 6,
                    'evening': 2,
                  };
                  provider.setPeriodCounts(defaultCounts);
                  
                  // 重置时长设置
                  final defaultClassDurations = {
                    'global': 45,
                    'morning': 45,
                    'afternoon': 45,
                    'evening': 45,
                  };
                  final defaultBreakDurations = {
                    'global': 5,
                    'morning': 5,
                    'afternoon': 5,
                    'evening': 5,
                  };
                  provider.setClassDuration(defaultClassDurations);
                  provider.setBreakDuration(defaultBreakDurations);
                },
                child: const Text('恢复默认时间表'),
              ),
            ),
            const SizedBox(height: 20),

            // 全局设置
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('全局设置', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('上课时长', style: theme.textTheme.bodyMedium),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Text('${classDuration['global'] ?? 45} 分钟', style: theme.textTheme.bodyLarge),
                                  Expanded(
                                    child: Slider(
                                      value: (classDuration['global'] ?? 45).toDouble(),
                                      min: 10,
                                      max: 120,
                                      divisions: 22,
                                      label: '${classDuration['global'] ?? 45} 分钟',
                                      onChanged: (value) {
                                        provider.updateClassDuration('global', value.toInt());
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('课间休息时长', style: theme.textTheme.bodyMedium),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Text('${breakDuration['global'] ?? 5} 分钟', style: theme.textTheme.bodyLarge),
                                  Expanded(
                                    child: Slider(
                                      value: (breakDuration['global'] ?? 5).toDouble(),
                                      min: 0,
                                      max: 60,
                                      divisions: 12,
                                      label: '${breakDuration['global'] ?? 5} 分钟',
                                      onChanged: (value) {
                                        provider.updateBreakDuration('global', value.toInt());
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // 分组设置
            ..._groups.asMap().entries.map((entry) {
              int index = entry.key;
              Map<String, dynamic> group = entry.value;
              String groupKey = group['key'];
              String groupName = group['name'];
              IconData icon = group['icon'];
              Color color = group['color'];
              
              // 计算分组开始节次
              int startPeriod = 1;
              if (index > 0) {
                for (int i = 0; i < index; i++) {
                  startPeriod += periodCounts[_groups[i]['key']] ?? 0;
                }
              }

              return Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 分组标题和节次数量设置
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(icon, color: color),
                              const SizedBox(width: 8),
                              Text('${groupName}课程节数', style: theme.textTheme.titleMedium),
                            ],
                          ),
                          Row(
                            children: [
                              IconButton(
                                onPressed: () async {
                                  int current = periodCounts[groupKey] ?? 0;
                                  if (current > 0) {
                                    // 显示确认对话框
                                    final confirmed = await showDialog<bool>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: const Text('确认修改'),
                                        content: Text('确定要减少${groupName}节次数量吗？超出的节次及关联数据会被移除。'),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(ctx, false),
                                            child: const Text('取消'),
                                          ),
                                          FilledButton(
                                            onPressed: () => Navigator.pop(ctx, true),
                                            child: const Text('确认'),
                                          ),
                                        ],
                                      ),
                                    );
                                    
                                    if (confirmed == true) {
                                      provider.updatePeriodCount(groupKey, current - 1);
                                    }
                                  }
                                },
                                icon: const Icon(Icons.remove),
                              ),
                              Text('${periodCounts[groupKey] ?? 0}', style: theme.textTheme.bodyLarge),
                              IconButton(
                                onPressed: () {
                                  int current = periodCounts[groupKey] ?? 0;
                                  if (current < 10) {
                                    provider.updatePeriodCount(groupKey, current + 1);
                                  }
                                },
                                icon: const Icon(Icons.add),
                              ),
                              IconButton(
                                onPressed: () {
                                  setState(() {
                                    _expanded[groupKey] = !(_expanded[groupKey] ?? true);
                                  });
                                },
                                icon: Icon(_expanded[groupKey] ?? true ? Icons.expand_less : Icons.expand_more),
                              ),
                            ],
                          ),
                        ],
                      ),
                      
                      if (_expanded[groupKey] ?? true) ...[
                        // 分组时长设置
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('上课时长', style: theme.textTheme.bodyMedium),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Text('${classDuration[groupKey] ?? classDuration['global'] ?? 45} 分钟', style: theme.textTheme.bodyLarge),
                                      Expanded(
                                        child: Slider(
                                          value: (classDuration[groupKey] ?? classDuration['global'] ?? 45).toDouble(),
                                          min: 10,
                                          max: 120,
                                          divisions: 22,
                                          label: '${classDuration[groupKey] ?? classDuration['global'] ?? 45} 分钟',
                                          onChanged: (value) {
                                            provider.updateClassDuration(groupKey, value.toInt());
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('课间休息时长', style: theme.textTheme.bodyMedium),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Text('${breakDuration[groupKey] ?? breakDuration['global'] ?? 5} 分钟', style: theme.textTheme.bodyLarge),
                                      Expanded(
                                        child: Slider(
                                          value: (breakDuration[groupKey] ?? breakDuration['global'] ?? 5).toDouble(),
                                          min: 0,
                                          max: 60,
                                          divisions: 12,
                                          label: '${breakDuration[groupKey] ?? breakDuration['global'] ?? 5} 分钟',
                                          onChanged: (value) {
                                            provider.updateBreakDuration(groupKey, value.toInt());
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        
                        // 重置按钮
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () {
                              resetGroupTimes(context, groupKey, startPeriod);
                            },
                            child: const Text('重置为默认时间'),
                          ),
                        ),
                        
                        // 节次列表
                        const SizedBox(height: 12),
                        ...List.generate(periodCounts[groupKey] ?? 0, (i) {
                          int period = startPeriod + i;
                          final time = periodTimes[period] ?? {'start': '00:00', 'end': '00:00'};
                          
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: GestureDetector(
                              onTap: () {
                                // 显示时间选择器
                                showDialog(
                                  context: context,
                                  builder: (ctx) => TimePickerDialog(
                                    period: period,
                                    initialStartTime: time['start']!,
                                    initialEndTime: time['end']!,
                                    onSave: (startTime, endTime) {
                                      updateGroupSubsequentTimes(context, groupKey, period, startTime, startPeriod);
                                    },
                                  ),
                                );
                              },
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('第 $period 节课', style: theme.textTheme.bodyMedium),
                                  Row(
                                    children: [
                                      Text('${time['start']} - ${time['end']}', style: theme.textTheme.bodyMedium),
                                      const SizedBox(width: 8),
                                      const Icon(Icons.chevron_right),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              );
            }).toList(),
          ],
        ),
      ),
    );
  }
}

// 时间选择器对话框
class TimePickerDialog extends StatefulWidget {
  final int period;
  final String initialStartTime;
  final String initialEndTime;
  final Function(String, String) onSave;

  const TimePickerDialog({
    required this.period,
    required this.initialStartTime,
    required this.initialEndTime,
    required this.onSave,
    super.key,
  });

  @override
  State<TimePickerDialog> createState() => _TimePickerDialogState();
}

class _TimePickerDialogState extends State<TimePickerDialog> {
  late TimeOfDay startTime;
  late TimeOfDay endTime;

  @override
  void initState() {
    super.initState();
    // 解析初始时间
    final startParts = widget.initialStartTime.split(':');
    startTime = TimeOfDay(hour: int.parse(startParts[0]), minute: int.parse(startParts[1]));
    
    final endParts = widget.initialEndTime.split(':');
    endTime = TimeOfDay(hour: int.parse(endParts[0]), minute: int.parse(endParts[1]));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('第 ${widget.period} 节课'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 开始时间选择
          ListTile(
            title: const Text('开始时间'),
            subtitle: Text('${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}'),
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: startTime,
                builder: (context, child) {
                  return MediaQuery(
                    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
                    child: child!,
                  );
                },
              );
              if (picked != null) {
                setState(() {
                  startTime = picked;
                });
              }
            },
          ),
          // 结束时间选择
          ListTile(
            title: const Text('结束时间'),
            subtitle: Text('${endTime.hour.toString().padLeft(2, '0')}:${endTime.minute.toString().padLeft(2, '0')}'),
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: endTime,
                builder: (context, child) {
                  return MediaQuery(
                    data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
                    child: child!,
                  );
                },
              );
              if (picked != null) {
                setState(() {
                  endTime = picked;
                });
              }
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            String start = '${startTime.hour.toString().padLeft(2, '0')}:${startTime.minute.toString().padLeft(2, '0')}';
            String end = '${endTime.hour.toString().padLeft(2, '0')}:${endTime.minute.toString().padLeft(2, '0')}';
            widget.onSave(start, end);
            Navigator.pop(context);
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}


// 课程卡片
class CourseCard extends StatelessWidget {
  final Course course;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const CourseCard({
    required this.course,
    required this.onEdit,
    required this.onDelete,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Get period times from ThemeProvider
    final themeProvider = Provider.of<ThemeProvider>(context);
    final periodTimes = themeProvider.periodTimes;
    
    // Calculate time range for the course
    String timeRange = '';
    if (periodTimes.containsKey(course.startPeriod)) {
      final startTime = periodTimes[course.startPeriod]!['start']!;
      final endPeriod = course.startPeriod + course.duration - 1;
      if (periodTimes.containsKey(endPeriod)) {
        final endTime = periodTimes[endPeriod]!['end']!;
        timeRange = '$startTime - $endTime';
      }
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 6,
              height: 60,
              decoration: BoxDecoration(
                color: getCourseColor(course.name),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    course.name,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    overflow: TextOverflow.visible,
                    softWrap: true,
                    maxLines: 4,
                  ),
                  const SizedBox(height: 6),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(Icons.person_outline, size: 16, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              course.teacher,
                              style: theme.textTheme.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(Icons.location_on_outlined, size: 16, color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              course.location,
                              style: theme.textTheme.bodySmall,
                              softWrap: true,
                              maxLines: 2,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '第 ${course.startPeriod}-${course.startPeriod + course.duration - 1} 节',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (timeRange.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              timeRange,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit, size: 20),
                  onPressed: onEdit,
                  color: theme.colorScheme.primary,
                ),
                IconButton(
                  icon: const Icon(Icons.delete, size: 20),
                  onPressed: onDelete,
                  color: theme.colorScheme.error,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}