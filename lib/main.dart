import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/login_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/hq25_intro_screen.dart';
import 'screens/life_status_screen.dart';
import 'screens/home_screen.dart';
import 'screens/reset_password_screen.dart';

// ============================================================
// S-TAP 앱 초기화
// ============================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://ugfrrqgzxxikimnapaqv.supabase.co',
    publishableKey: 'sb_publishable_LpOpF42cBIJN5PpUYAR0yQ_dreieJW2',
  );

  runApp(const STapApp());
}

// ============================================================
// S-TAP 앱 최상위 위젯
//
// - 앱 전체 로그아웃 이벤트 감시
// - 일반 로그인 / 익명 로그인 로그아웃 지원
// - 로그아웃 시 내비게이션 초기화
// - AuthGate를 통한 로그인 화면 복귀
// ============================================================

class STapApp extends StatefulWidget {
  const STapApp({super.key});

  @override
  State<STapApp> createState() => _STapAppState();
}

class _STapAppState extends State<STapApp> {
  StreamSubscription<AuthState>? _authSubscription;

  GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();

    // 앱이 실행되는 동안 로그아웃 상태를 계속 감시
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen(
      (data) {
        if (!mounted) return;

        // 일반 로그인 및 익명 로그인 모두 적용
        if (data.event == AuthChangeEvent.signedOut) {
          debugPrint('S-TAP 로그아웃 감지');

          // Navigator를 새로 생성하여
          // 기존 홈 화면 및 모든 하위 화면 제거
          setState(() {
            _navigatorKey = GlobalKey<NavigatorState>();
          });

          debugPrint('S-TAP 내비게이션 초기화 완료');
        }
      },

      onError: (Object error, StackTrace stackTrace) {
        debugPrint('S-TAP 인증 상태 감시 오류: ${error.runtimeType}');
      },
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,

      debugShowCheckedModeBanner: false,

      title: 'S-TAP',

      theme: ThemeData(
        useMaterial3: true,

        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF00A87E)),

        scaffoldBackgroundColor: const Color(0xFFF5FFFB),
      ),

      home: const AuthGate(),
    );
  }
}

// ============================================================
// 로그인 / 비밀번호 복구 상태 확인
// ============================================================

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  StreamSubscription<AuthState>? _authSubscription;

  Session? _session;

  bool _isPasswordRecovery = false;

  @override
  void initState() {
    super.initState();

    // 현재 로그인 세션 확인
    _session = Supabase.instance.client.auth.currentSession;

    // 로그인 상태 변경 감시
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen(
      (data) {
        if (!mounted) return;

        setState(() {
          _session = data.session;

          // 비밀번호 재설정 링크로 들어온 경우
          if (data.event == AuthChangeEvent.passwordRecovery) {
            _isPasswordRecovery = true;
          }

          // 로그아웃 상태 처리
          if (data.event == AuthChangeEvent.signedOut) {
            _isPasswordRecovery = false;
            _session = null;
          }
        });
      },

      onError: (Object error, StackTrace stackTrace) {
        // 인증 스트림의 오류가
        // 앱 전체 오류로 이어지지 않도록 처리
        debugPrint('AuthGate 인증 오류: ${error.runtimeType}');
      },
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();

    super.dispose();
  }

  // ============================================================
  // 비밀번호 재설정 완료 또는 취소
  // ============================================================

  Future<void> _finishPasswordRecovery() async {
    await Supabase.instance.client.auth.signOut();

    if (!mounted) return;

    setState(() {
      _isPasswordRecovery = false;
      _session = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // ==========================================================
    // 1. 비밀번호 재설정 사용자
    // ==========================================================

    if (_isPasswordRecovery && _session != null) {
      return ResetPasswordScreen(onFinished: _finishPasswordRecovery);
    }

    // ==========================================================
    // 2. 로그인하지 않은 사용자
    // ==========================================================

    if (_session == null) {
      return const LoginScreen();
    }

    // ==========================================================
    // 3. 일반 로그인 및 익명 로그인 사용자
    // ==========================================================

    return UserStateGate(key: ValueKey(_session!.user.id));
  }
}

// ============================================================
// 사용자 진행 상태 확인
//
// - 온보딩 완료 여부
// - 초기 HQ-25 검사 완료 여부
// - 초기 생활상태 검사 완료 여부
// - 홈 화면 이동
// ============================================================

class UserStateGate extends StatefulWidget {
  const UserStateGate({super.key});

  @override
  State<UserStateGate> createState() => _UserStateGateState();
}

class _UserStateGateState extends State<UserStateGate> {
  late Future<UserRouteState> _userStateFuture;

  @override
  void initState() {
    super.initState();

    _userStateFuture = _loadUserState();
  }

  // ============================================================
  // 사용자 진행 상태 불러오기
  // ============================================================

  Future<UserRouteState> _loadUserState() async {
    final user = Supabase.instance.client.auth.currentUser;

    if (user == null) {
      return const UserRouteState(
        profile: null,
        hasInitialHq25: false,
        hasInitialLifeStatus: false,
      );
    }

    // ==========================================================
    // 1. 프로필 확인
    // ==========================================================

    final profile = await Supabase.instance.client
        .from('profiles_v2')
        .select()
        .eq('id', user.id)
        .maybeSingle();

    // 프로필이 없으면 온보딩 전 상태
    if (profile == null) {
      return const UserRouteState(
        profile: null,
        hasInitialHq25: false,
        hasInitialLifeStatus: false,
      );
    }

    final onboardingCompleted = profile['onboarding_completed'] == true;

    // 온보딩 미완료 상태
    if (!onboardingCompleted) {
      return UserRouteState(
        profile: profile,
        hasInitialHq25: false,
        hasInitialLifeStatus: false,
      );
    }

    // ==========================================================
    // 2. 초기 HQ-25 검사 확인
    // ==========================================================

    final initialHq25 = await Supabase.instance.client
        .from('hq25_assessments')
        .select('id')
        .eq('user_id', user.id)
        .eq('assessment_type', 'initial')
        .limit(1)
        .maybeSingle();

    final hasInitialHq25 = initialHq25 != null;

    // HQ-25 초기검사 미완료
    if (!hasInitialHq25) {
      return UserRouteState(
        profile: profile,
        hasInitialHq25: false,
        hasInitialLifeStatus: false,
      );
    }

    // ==========================================================
    // 3. 초기 생활상태 확인
    // ==========================================================

    final initialLifeStatus = await Supabase.instance.client
        .from('life_status_assessments')
        .select('id')
        .eq('user_id', user.id)
        .eq('assessment_type', 'initial')
        .limit(1)
        .maybeSingle();

    final hasInitialLifeStatus = initialLifeStatus != null;

    return UserRouteState(
      profile: profile,
      hasInitialHq25: hasInitialHq25,
      hasInitialLifeStatus: hasInitialLifeStatus,
    );
  }

  // ============================================================
  // 사용자 상태별 화면 구성
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserRouteState>(
      future: _userStateFuture,

      builder: (context, snapshot) {
        // ======================================================
        // 인증 세션 확인
        //
        // 로그아웃 이후 사용자 정보 화면이
        // 표시되는 것을 방지
        // ======================================================

        if (Supabase.instance.client.auth.currentSession == null) {
          return const LoginScreen();
        }

        // ======================================================
        // 불러오는 중
        // ======================================================

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Color(0xFFF5FFFB),

            body: Center(
              child: CircularProgressIndicator(color: Color(0xFF00A87E)),
            ),
          );
        }

        // ======================================================
        // 오류 발생
        // ======================================================

        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: const Color(0xFFF5FFFB),

            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),

                child: Text(
                  '사용자 정보를 불러오는 중 오류가 발생했습니다.\n\n'
                  '${snapshot.error}',

                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }

        final state = snapshot.data;

        if (state == null) {
          return const LoginScreen();
        }

        final profile = state.profile;

        // ======================================================
        // 프로필 없음
        // → 온보딩
        // ======================================================

        if (profile == null) {
          return const OnboardingScreen();
        }

        final onboardingCompleted = profile['onboarding_completed'] == true;

        // ======================================================
        // 온보딩 미완료
        // ======================================================

        if (!onboardingCompleted) {
          return const OnboardingScreen();
        }

        // ======================================================
        // 초기 HQ-25 검사 미완료
        // ======================================================

        if (!state.hasInitialHq25) {
          return const Hq25IntroScreen();
        }

        // ======================================================
        // HQ-25 완료
        // 초기 생활상태 입력 미완료
        // ======================================================

        if (!state.hasInitialLifeStatus) {
          return const LifeStatusScreen();
        }

        // ======================================================
        // 온보딩 + HQ-25 + 생활상태 모두 완료
        // ======================================================

        return const HomeScreen();
      },
    );
  }
}

// ============================================================
// 사용자 진행 상태 데이터 모델
// ============================================================

class UserRouteState {
  final Map<String, dynamic>? profile;

  final bool hasInitialHq25;

  final bool hasInitialLifeStatus;

  const UserRouteState({
    required this.profile,
    required this.hasInitialHq25,
    required this.hasInitialLifeStatus,
  });
}
