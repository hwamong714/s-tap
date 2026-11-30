import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/mission_recommendation_service.dart';

// ============================================================
// S-TAP 일상 미션 상세 화면 v2.2
//
// - 기존 일상 미션 상세 디자인 유지
// - 미션 완료 / 어려움 기록
// - 완료 기록 ID 기반 DB 재조회
// - 미션 수행 후 체감 난이도 피드백
// - 추가 도전 의사 확인
// - 피드백 저장 실패 시 재시도
// - 일반 회원 및 익명 회원 공통 적용
// - 한국 표준시 기준 날짜 처리
// ============================================================

class MissionDetailScreen extends StatefulWidget {
  final String missionCode;
  final RecommendedMission? recommendedMission;

  const MissionDetailScreen({
    super.key,
    this.missionCode = 'walk_5min',
    this.recommendedMission,
  });

  @override
  State<MissionDetailScreen> createState() => _MissionDetailScreenState();
}

// ============================================================
// 미션 피드백 선택 모델
// ============================================================

class _MissionFeedbackChoice {
  final String rating;
  final bool wantsMoreChallenge;

  const _MissionFeedbackChoice(this.rating, this.wantsMoreChallenge);
}

// ============================================================
// 화면 상태
// ============================================================

class _MissionDetailScreenState extends State<MissionDetailScreen> {
  static const Color primaryColor = Color(0xFF00A87E);
  static const Color orangeColor = Color(0xFFEF8B2C);
  static const Color backgroundColor = Color(0xFFF5FFFB);

  Map<String, dynamic>? mission;
  Map<String, dynamic>? todayRecord;

  bool isLoadingMission = true;
  bool isSaving = false;
  bool _completionInProgress = false;

  String? loadError;

  SupabaseClient get _db => Supabase.instance.client;

  @override
  void initState() {
    super.initState();

    _loadMissionAndRecord();
  }

  // ============================================================
  // 1. 한국 표준시 기준 날짜
  // ============================================================

  DateTime _koreaNow() {
    return DateTime.now().toUtc().add(const Duration(hours: 9));
  }

  String _dateString(DateTime dateTime) {
    final year = dateTime.year.toString().padLeft(4, '0');
    final month = dateTime.month.toString().padLeft(2, '0');
    final day = dateTime.day.toString().padLeft(2, '0');

    return '$year-$month-$day';
  }

  String _today() {
    return _dateString(_koreaNow());
  }

  // ============================================================
  // 2. 미션 및 오늘 기록 불러오기
  // ============================================================

  Future<void> _loadMissionAndRecord() async {
    if (!mounted) return;

    setState(() {
      isLoadingMission = true;
      loadError = null;
    });

    try {
      final currentMission = await _db
          .from('missions')
          .select(
            'id, code, mission_kind, category, title, description, '
            'reason, instructions, difficulty, estimated_minutes, '
            'is_active',
          )
          .eq('code', widget.missionCode)
          .eq('is_active', true)
          .maybeSingle();

      if (!mounted) return;

      if (currentMission == null) {
        setState(() {
          mission = null;
          todayRecord = null;
          isLoadingMission = false;
          loadError = '미션을 찾을 수 없어요.';
        });

        return;
      }

      final user = _db.auth.currentUser;

      // 익명 사용자도 currentUser와 고유 ID가 존재함
      if (user == null) {
        setState(() {
          mission = null;
          todayRecord = null;
          isLoadingMission = false;
          loadError = '로그인 정보를 확인할 수 없어요.';
        });

        return;
      }

      final existingRecord = await _db
          .from('mission_records')
          .select(
            'id, user_id, mission_id, record_date, status, '
            'difficulty_reason, completed_at, created_at, updated_at',
          )
          .eq('user_id', user.id)
          .eq('mission_id', currentMission['id'])
          .eq('record_date', _today())
          .maybeSingle();

      if (!mounted) return;

      setState(() {
        mission = currentMission;
        todayRecord = existingRecord;
        isLoadingMission = false;
        loadError = null;
      });
    } catch (error) {
      debugPrint('미션 불러오기 오류: ${error.runtimeType}');

      if (!mounted) return;

      setState(() {
        mission = null;
        todayRecord = null;
        isLoadingMission = false;
        loadError =
            '미션을 불러오지 못했어요.\n'
            '네트워크 연결을 확인해 주세요.';
      });
    }
  }

  // ============================================================
  // 3. 미션 결과 저장
  //
  // insert + select를 통해 실제 저장된 기록을 반환받음
  // 동일한 날짜의 동일 미션은 중복 기록하지 않음
  // ============================================================

  Future<bool> _saveMissionRecord({
    required String status,
    String? difficultyReason,
  }) async {
    if (isSaving) {
      return false;
    }

    if (todayRecord != null) {
      _showErrorMessage('오늘의 미션은 이미 기록되어 있어요.');

      return false;
    }

    final currentMission = mission;

    if (currentMission == null) {
      _showErrorMessage('미션 정보를 확인할 수 없어요.');

      return false;
    }

    final user = _db.auth.currentUser;

    if (user == null) {
      _showErrorMessage('로그인 정보를 확인할 수 없어요.');

      return false;
    }

    final missionId = currentMission['id']?.toString();

    if (missionId == null || missionId.trim().isEmpty) {
      _showErrorMessage('미션 정보를 확인할 수 없어요.');

      return false;
    }

    setState(() {
      isSaving = true;
    });

    try {
      final now = DateTime.now().toUtc();

      final recordDate = _dateString(now.add(const Duration(hours: 9)));

      final insertedRecord = await _db
          .from('mission_records')
          .insert({
            'user_id': user.id,
            'mission_id': missionId,
            'record_date': recordDate,
            'status': status,
            'difficulty_reason': difficultyReason,
            'completed_at': status == 'completed'
                ? now.toIso8601String()
                : null,
            'updated_at': now.toIso8601String(),
          })
          .select(
            'id, user_id, mission_id, record_date, status, '
            'difficulty_reason, completed_at, created_at, updated_at',
          )
          .single();

      if (!mounted) return false;

      setState(() {
        todayRecord = insertedRecord;
        isSaving = false;
      });

      debugPrint('S-TAP 미션 기록 저장 완료: $status');

      return true;
    } on PostgrestException catch (error) {
      if (!mounted) return false;

      setState(() {
        isSaving = false;
      });

      // 동일 날짜에 동일 미션이 이미 기록된 경우
      if (error.code == '23505') {
        await _loadMissionAndRecord();

        if (!mounted) return false;

        _showErrorMessage('오늘의 미션은 이미 기록되어 있어요.');

        return false;
      }

      debugPrint('미션 기록 저장 오류 코드: ${error.code}');

      _showErrorMessage('미션 기록을 저장하지 못했어요.');

      return false;
    } catch (error) {
      debugPrint('미션 기록 저장 오류: ${error.runtimeType}');

      if (!mounted) return false;

      setState(() {
        isSaving = false;
      });

      _showErrorMessage('미션 기록을 저장하지 못했어요.');

      return false;
    }
  }

  // ============================================================
  // 4. 오류 안내
  // ============================================================

  void _showErrorMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  // ============================================================
  // 5. 고유 Record ID 기반 완료 기록 재조회
  //
  // 날짜가 아닌 실제 저장된 기록 ID를 사용
  //
  // 검증 항목
  // - 기록 ID
  // - 현재 사용자 ID
  // - 미션 ID
  // - 완료 상태
  //
  // 일반 회원과 익명 회원을 구분하지 않음
  // ============================================================

  Future<Map<String, dynamic>> _verifyCompletedRecord({
    required String recordId,
    required String missionId,
    required String userId,
  }) async {
    final user = _db.auth.currentUser;

    if (user == null || user.id != userId) {
      throw StateError('사용자 인증 상태가 변경되었습니다.');
    }

    final record = await _db
        .from('mission_records')
        .select('id, user_id, mission_id, record_date, status, completed_at')
        .eq('id', recordId)
        .eq('user_id', userId)
        .eq('mission_id', missionId)
        .eq('status', 'completed')
        .single();

    if (record['id'].toString() != recordId ||
        record['user_id'].toString() != userId ||
        record['mission_id'].toString() != missionId ||
        record['status'] != 'completed') {
      throw StateError('완료 기록 검증에 실패했습니다.');
    }

    debugPrint('S-TAP 미션 완료 기록 검증 성공');

    return record;
  }

  // ============================================================
  // 6. 재시도 안내 팝업
  // ============================================================

  Future<bool> _askRetry({
    required String title,
    required String description,
  }) async {
    if (!mounted) return false;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(description),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('건너뛰기'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: primaryColor),
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('다시 시도'),
            ),
          ],
        );
      },
    );

    return result == true;
  }

  // ============================================================
  // 7. 피드백 저장용 미션 정보 구성
  //
  // 기존 추천 미션 객체가 있으면 사용
  // 다른 화면에서 상세 화면에 직접 접근한 경우에는
  // DB에서 조회한 실제 미션 정보를 사용
  //
  // saveFeedback()에서는 id, category, difficulty를 사용함
  // ============================================================

  RecommendedMission _feedbackMission() {
    final currentMission = mission;

    if (currentMission == null) {
      throw StateError('미션 정보가 없습니다.');
    }

    final missionId = currentMission['id']?.toString() ?? '';

    final category = currentMission['category']?.toString() ?? '';

    final difficulty = _difficulty;

    if (missionId.isEmpty ||
        category.isEmpty ||
        difficulty < 1 ||
        difficulty > 3) {
      throw StateError('피드백 저장에 필요한 미션 정보가 올바르지 않습니다.');
    }

    final recommended = widget.recommendedMission;

    if (recommended != null &&
        recommended.id == missionId &&
        recommended.category == category &&
        recommended.difficulty == difficulty) {
      return recommended;
    }

    // 추천 화면을 거치지 않고 진입한 경우의 저장용 객체
    // 점수 필드는 피드백 저장에 사용되지 않음
    return RecommendedMission(
      id: missionId,
      code: currentMission['code'].toString(),
      title: _missionTitle,
      description: _missionDescription,
      category: category,
      difficulty: difficulty,
      estimatedMinutes: _estimatedMinutes ?? 5,
      interestScore: 0,
      feasibilityScore: 0,
      difficultyScore: 0,
      historyScore: 0,
    );
  }

  // ============================================================
  // 8. 미션 수행 피드백 팝업
  // ============================================================

  Future<_MissionFeedbackChoice?> _askFeedback() {
    String? chosen;
    bool wantsChallenge = false;

    return showModalBottomSheet<_MissionFeedbackChoice>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (innerContext, change) {
            Widget option(String value, String title, String description) {
              final selected = chosen == value;

              return InkWell(
                onTap: () {
                  change(() {
                    chosen = value;

                    if (value != 'easy') {
                      wantsChallenge = false;
                    }
                  });
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 9),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFEAFBF5)
                        : const Color(0xFFF8FAF9),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected ? primaryColor : const Color(0xFFE4E9E7),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: selected ? primaryColor : Colors.grey,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              description,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  18 + MediaQuery.viewInsetsOf(innerContext).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '이번 미션은 어떠셨나요?',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),

                    const SizedBox(height: 7),

                    Text(
                      _missionTitle,
                      style: const TextStyle(
                        color: primaryColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),

                    const SizedBox(height: 8),

                    const Text(
                      '느끼신 난이도를 알려주시면 '
                      '앞으로 더 알맞은 미션을 추천해 드려요.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: Colors.black54,
                      ),
                    ),

                    const SizedBox(height: 15),

                    option('easy', '😊 쉬웠어요', '부담 없이 할 수 있었어요.'),

                    option('okay', '🙂 적당했어요', '지금 나에게 알맞았어요.'),

                    option('hard', '😥 부담스러웠어요', '다음에는 쉬운 대안이 좋아요.'),

                    if (chosen == 'easy')
                      CheckboxListTile(
                        value: wantsChallenge,
                        onChanged: (value) {
                          change(() {
                            wantsChallenge = value ?? false;
                          });
                        },
                        activeColor: primaryColor,
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          '다음에는 조금 더 도전해보고 싶어요',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),

                    const SizedBox(height: 8),

                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: primaryColor,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        onPressed: chosen == null
                            ? null
                            : () {
                                Navigator.pop(
                                  sheetContext,
                                  _MissionFeedbackChoice(
                                    chosen!,
                                    wantsChallenge,
                                  ),
                                );
                              },
                        child: const Text('피드백 저장하기'),
                      ),
                    ),

                    Center(
                      child: TextButton(
                        onPressed: () {
                          Navigator.pop(sheetContext);
                        },
                        child: const Text('건너뛰기'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ============================================================
  // 9. 완료 기록 검증 및 피드백 처리
  // ============================================================

  Future<void> _handleMissionFeedback(Map<String, dynamic> savedRecord) async {
    final recordId = savedRecord['id']?.toString() ?? '';

    final missionId = savedRecord['mission_id']?.toString() ?? '';

    final userId = savedRecord['user_id']?.toString() ?? '';

    if (recordId.isEmpty || missionId.isEmpty || userId.isEmpty) {
      _showErrorMessage('완료 기록 정보를 확인할 수 없어요.');

      return;
    }

    // ----------------------------------------------------------
    // 1. 실제 저장된 완료 기록을 ID 기준으로 다시 조회
    // ----------------------------------------------------------

    Map<String, dynamic>? verifiedRecord;

    while (mounted) {
      try {
        verifiedRecord = await _verifyCompletedRecord(
          recordId: recordId,
          missionId: missionId,
          userId: userId,
        );

        break;
      } catch (error) {
        debugPrint(
          '미션 완료 기록 재조회 오류: '
          '${error.runtimeType}',
        );

        if (!mounted) return;

        final retry = await _askRetry(
          title: '완료 기록을 확인하지 못했어요',
          description:
              '미션 완료 기록을 다시 확인하지 못했어요.\n\n'
              '다시 시도하거나 피드백을 건너뛸 수 있어요.',
        );

        if (!retry) return;
      }
    }

    if (!mounted || verifiedRecord == null) {
      return;
    }

    if (_db.auth.currentUser?.id != userId) {
      _showErrorMessage('사용자 인증 상태가 변경되었어요.');

      return;
    }

    // ----------------------------------------------------------
    // 2. 검증 성공 후 피드백 팝업 표시
    // ----------------------------------------------------------

    final feedback = await _askFeedback();

    if (!mounted || feedback == null) {
      return;
    }

    // ----------------------------------------------------------
    // 3. 기존 추천 서비스의 피드백 저장 함수 활용
    //
    // saveFeedback() 내부에서 기록 ID와 사용자 소유권,
    // 미션 완료 여부를 한 번 더 검증함
    // ----------------------------------------------------------

    while (mounted) {
      try {
        if (_db.auth.currentUser?.id != userId) {
          throw StateError('사용자 인증 상태가 변경되었습니다.');
        }

        await MissionRecommendationService.saveFeedback(
          mission: _feedbackMission(),
          recordId: verifiedRecord['id'].toString(),
          rating: feedback.rating,
          wantsMoreChallenge: feedback.wantsMoreChallenge,
        );

        if (!mounted) return;

        debugPrint('S-TAP 미션 피드백 저장 완료');

        _showErrorMessage('피드백을 저장했어요. 감사합니다!');

        return;
      } catch (error) {
        debugPrint(
          '미션 피드백 저장 오류: '
          '${error.runtimeType}',
        );

        if (!mounted) return;

        final retry = await _askRetry(
          title: '피드백을 저장하지 못했어요',
          description:
              '미션 완료 기록은 저장되어 있어요.\n\n'
              '선택하신 피드백을 다시 저장하거나 '
              '건너뛸 수 있어요.',
        );

        if (!retry) return;
      }
    }
  }

  // ============================================================
  // 10. 미션 완료 축하 팝업
  //
  // 기존 홈으로 돌아가기 버튼을 계속하기로 변경
  // 이곳에서는 팝업만 닫음
  // ============================================================

  Future<void> _showCompletionDialog() async {
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            contentPadding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 66,
                  height: 66,
                  decoration: const BoxDecoration(
                    color: Color(0xFFE8FFF6),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: primaryColor,
                    size: 38,
                  ),
                ),

                const SizedBox(height: 18),

                const Text(
                  '오늘의 한 걸음을 완료했어요!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF151918),
                  ),
                ),

                const SizedBox(height: 10),

                const Text(
                  '오늘 미션은 완료로 기록되었어요.\n'
                  '이 기록은 오늘 동안 변경되지 않아요.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    color: Color(0xFF666C69),
                  ),
                ),

                const SizedBox(height: 22),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: () {
                      Navigator.of(dialogContext).pop();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    child: const Text(
                      '계속하기',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ============================================================
  // 11. 미션 완료 전체 처리
  //
  // 완료 저장
  // → 축하 팝업
  // → ID 기반 완료 기록 재조회
  // → 피드백 입력
  // → 피드백 저장 또는 건너뛰기
  // → 이전 화면 복귀
  // ============================================================

  Future<void> _completeMission() async {
    if (_completionInProgress || isSaving) {
      return;
    }

    setState(() {
      _completionInProgress = true;
    });

    try {
      final saved = await _saveMissionRecord(status: 'completed');

      if (!saved || !mounted) {
        return;
      }

      final savedRecord = todayRecord;

      if (savedRecord == null) {
        _showErrorMessage('완료 기록을 확인할 수 없어요.');

        return;
      }

      // 방금 저장한 실제 기록을 별도로 확보
      final completedRecord = Map<String, dynamic>.from(savedRecord);

      // 완료 축하 팝업
      await _showCompletionDialog();

      if (!mounted) return;

      // 기록 재조회 및 피드백
      await _handleMissionFeedback(completedRecord);

      if (!mounted) return;

      // 추천 화면에 완료 사실 전달
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) {
        setState(() {
          _completionInProgress = false;
        });
      }
    }
  }

  // ============================================================
  // 12. 오늘은 어려워요
  //
  // 완료하지 못한 경우 기존 어려움 사유만 기록
  // 별도의 완료 피드백은 표시하지 않음
  // ============================================================

  Future<void> _showDifficultySheet() async {
    if (todayRecord != null || isSaving || _completionInProgress) {
      return;
    }

    String? selectedReason;
    bool isSheetSaving = false;

    final recorded = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: false,
      enableDrag: false,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (innerContext, setSheetState) {
            final reasons = [
              '기분이나 컨디션이 좋지 않았어요',
              '밖에 나가는 것이 부담스러웠어요',
              '사람을 마주치는 것이 부담스러웠어요',
              '시간이 부족했어요',
              '미션이 너무 어려웠어요',
              '기타',
            ];

            return PopScope(
              canPop: !isSheetSaving,
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 42,
                            height: 5,
                            decoration: BoxDecoration(
                              color: const Color(0xFFD7DDDB),
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                        ),

                        const SizedBox(height: 22),

                        const Text(
                          '오늘은 어떤 점이 어려웠나요?',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF151918),
                          ),
                        ),

                        const SizedBox(height: 8),

                        const Text(
                          '괜찮아요. 오늘의 상태를 기록해두면 '
                          '앞으로 활동을 조절하는 데 '
                          '도움이 될 수 있어요.',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.5,
                            color: Color(0xFF707572),
                          ),
                        ),

                        const SizedBox(height: 18),

                        ...reasons.map((reason) {
                          final selected = selectedReason == reason;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: InkWell(
                              onTap: isSheetSaving
                                  ? null
                                  : () {
                                      setSheetState(() {
                                        selectedReason = reason;
                                      });
                                    },
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 15,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xFFFFF3E4)
                                      : const Color(0xFFF8FAF9),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: selected
                                        ? const Color(0xFFF6B46F)
                                        : const Color(0xFFE1E6E4),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      selected
                                          ? Icons.radio_button_checked
                                          : Icons.radio_button_off,
                                      color: selected
                                          ? orangeColor
                                          : const Color(0xFF9A9F9D),
                                    ),

                                    const SizedBox(width: 12),

                                    Expanded(
                                      child: Text(
                                        reason,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: const Color(0xFF353938),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),

                        const SizedBox(height: 10),

                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: FilledButton(
                            onPressed: selectedReason == null || isSheetSaving
                                ? null
                                : () async {
                                    setSheetState(() {
                                      isSheetSaving = true;
                                    });

                                    final saved = await _saveMissionRecord(
                                      status: 'difficult',
                                      difficultyReason: selectedReason,
                                    );

                                    if (!mounted || !sheetContext.mounted) {
                                      return;
                                    }

                                    if (!saved) {
                                      setSheetState(() {
                                        isSheetSaving = false;
                                      });

                                      return;
                                    }

                                    Navigator.of(sheetContext).pop(true);
                                  },

                            style: FilledButton.styleFrom(
                              backgroundColor: orangeColor,
                              disabledBackgroundColor: const Color(0xFFE4E7E6),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(17),
                              ),
                            ),

                            child: isSheetSaving
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    '기록하기',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                          ),
                        ),

                        Center(
                          child: TextButton(
                            onPressed: isSheetSaving
                                ? null
                                : () {
                                    Navigator.of(sheetContext).pop(false);
                                  },
                            child: const Text('취소'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (!mounted) return;

    if (recorded == true) {
      _showErrorMessage('오늘은 어려웠던 미션으로 기록했어요.');

      Navigator.of(context).pop(true);
    }
  }

  // ============================================================
  // 13. 미션 데이터
  // ============================================================

  String get _missionTitle {
    return mission?['title']?.toString() ?? '오늘의 일상 미션';
  }

  String get _missionDescription {
    return mission?['description']?.toString() ?? '';
  }

  String get _missionReason {
    return mission?['reason']?.toString() ?? '';
  }

  String get _missionInstructions {
    return mission?['instructions']?.toString() ?? '';
  }

  int get _difficulty {
    final value = mission?['difficulty'];

    if (value is int) {
      return value;
    }

    return int.tryParse(value?.toString() ?? '') ?? 1;
  }

  int? get _estimatedMinutes {
    final value = mission?['estimated_minutes'];

    if (value == null) {
      return null;
    }

    if (value is int) {
      return value;
    }

    return int.tryParse(value.toString());
  }

  String get _difficultyLabel {
    switch (_difficulty) {
      case 1:
        return '가볍게 시작하기';

      case 2:
        return '조금 도전해보기';

      case 3:
        return '도전해보기';

      default:
        return '가볍게 시작하기';
    }
  }

  String get _estimatedTimeLabel {
    final minutes = _estimatedMinutes;

    if (minutes == null) {
      return '자유롭게';
    }

    return '약 $minutes분';
  }

  String get _categoryLabel {
    final category = mission?['category']?.toString();

    switch (category) {
      case 'outing':
        return '외출 · 일상 활동';

      case 'social':
        return '대인관계';

      case 'routine':
        return '생활 루틴';

      case 'emotion':
        return '감정 표현';

      case 'self_care':
        return '자기관리';

      case 'community':
        return '사회 활동';

      default:
        return '일상 활동';
    }
  }

  IconData get _missionIcon {
    final category = mission?['category']?.toString();

    switch (category) {
      case 'outing':
        return Icons.directions_walk_rounded;

      case 'social':
        return Icons.people_alt_outlined;

      case 'routine':
        return Icons.schedule_rounded;

      case 'emotion':
        return Icons.sentiment_satisfied_alt_rounded;

      case 'self_care':
        return Icons.self_improvement_rounded;

      case 'community':
        return Icons.location_city_rounded;

      default:
        return Icons.directions_walk_rounded;
    }
  }

  // ============================================================
  // 14. 오늘 미션 기록 상태
  // ============================================================

  String? get _todayStatus {
    return todayRecord?['status']?.toString();
  }

  bool get _isCompletedToday {
    return _todayStatus == 'completed';
  }

  bool get _isDifficultToday {
    return _todayStatus == 'difficult';
  }

  String? get _difficultyReason {
    return todayRecord?['difficulty_reason']?.toString();
  }

  // ============================================================
  // 15. 메인 화면
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_completionInProgress && !isSaving,
      child: Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          backgroundColor: backgroundColor,
          surfaceTintColor: backgroundColor,
          elevation: 0,
          automaticallyImplyLeading: !_completionInProgress && !isSaving,
          title: const Text(
            '오늘의 일상 미션',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              color: Color(0xFF151918),
            ),
          ),
        ),
        body: SafeArea(child: _buildBody()),
      ),
    );
  }

  Widget _buildBody() {
    if (isLoadingMission) {
      return const Center(
        child: CircularProgressIndicator(color: primaryColor),
      );
    }

    if (loadError != null || mission == null) {
      return _buildErrorScreen();
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildMissionMainCard(),

          const SizedBox(height: 18),

          _buildMissionInfoCard(),

          const SizedBox(height: 18),

          _buildReasonCard(),

          if (_missionInstructions.trim().isNotEmpty) ...[
            const SizedBox(height: 18),
            _buildInstructionsCard(),
          ],

          const SizedBox(height: 26),

          if (_completionInProgress && todayRecord != null)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: Column(
                  children: [
                    CircularProgressIndicator(
                      color: primaryColor,
                      strokeWidth: 2.5,
                    ),
                    SizedBox(height: 12),
                    Text(
                      '완료 기록과 피드백을 처리하고 있어요.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54, fontSize: 13),
                    ),
                  ],
                ),
              ),
            )
          else if (todayRecord == null)
            _buildActionButtons()
          else
            _buildRecordedStatusCard(),
        ],
      ),
    );
  }

  // ============================================================
  // 16. 오류 화면
  // ============================================================

  Widget _buildErrorScreen() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: Color(0xFFFFF0D9),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 36,
                color: orangeColor,
              ),
            ),

            const SizedBox(height: 18),

            Text(
              loadError ?? '미션을 불러오지 못했어요.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                height: 1.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF151918),
              ),
            ),

            const SizedBox(height: 22),

            FilledButton(
              onPressed: _loadMissionAndRecord,
              style: FilledButton.styleFrom(backgroundColor: primaryColor),
              child: const Text('다시 불러오기'),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // 17. 메인 미션 카드
  // ============================================================

  Widget _buildMissionMainCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBF4),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xFFFFE1B8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFFFEED7),
              borderRadius: BorderRadius.circular(30),
            ),
            child: const Text(
              '오늘의 일상 미션',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Color(0xFFC86B17),
              ),
            ),
          ),

          const SizedBox(height: 24),

          Center(
            child: Container(
              width: 86,
              height: 86,
              decoration: BoxDecoration(
                color: const Color(0xFFFFEED7),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(_missionIcon, size: 46, color: orangeColor),
            ),
          ),

          const SizedBox(height: 24),

          Center(
            child: Text(
              _missionTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 25,
                height: 1.3,
                fontWeight: FontWeight.w900,
                color: Color(0xFF151918),
              ),
            ),
          ),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            child: Text(
              _missionDescription,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                height: 1.6,
                color: Color(0xFF666C69),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // 18. 미션 정보 카드
  // ============================================================

  Widget _buildMissionInfoCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE4E9E7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '미션 정보',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w900,
              color: Color(0xFF151918),
            ),
          ),

          const SizedBox(height: 18),

          _MissionInfoRow(
            icon: Icons.speed_rounded,
            title: '난이도',
            value: _difficultyLabel,
          ),

          const SizedBox(height: 16),

          _MissionInfoRow(
            icon: Icons.schedule_rounded,
            title: '예상 시간',
            value: _estimatedTimeLabel,
          ),

          const SizedBox(height: 16),

          _MissionInfoRow(
            icon: Icons.category_outlined,
            title: '활동 영역',
            value: _categoryLabel,
          ),
        ],
      ),
    );
  }

  // ============================================================
  // 19. 미션 이유 카드
  // ============================================================

  Widget _buildReasonCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE4E9E7)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.lightbulb_outline_rounded,
            color: primaryColor,
            size: 26,
          ),

          const SizedBox(width: 14),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '왜 이 미션을 하나요?',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF151918),
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  _missionReason,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    color: Color(0xFF666C69),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // 20. 미션 수행 방법 카드
  // ============================================================

  Widget _buildInstructionsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE4E9E7)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.checklist_rounded, color: primaryColor, size: 26),

          const SizedBox(width: 14),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '이렇게 해봐요',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF151918),
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  _missionInstructions,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.55,
                    color: Color(0xFF666C69),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // 21. 미션 완료 및 어려움 버튼
  // ============================================================

  Widget _buildActionButtons() {
    final busy = isSaving || _completionInProgress;

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 58,
          child: FilledButton.icon(
            onPressed: busy ? null : _completeMission,
            style: FilledButton.styleFrom(
              backgroundColor: primaryColor,
              disabledBackgroundColor: primaryColor.withValues(alpha: 0.45),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            icon: busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline_rounded),
            label: Text(
              busy ? '저장 중...' : '완료했어요',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
            ),
          ),
        ),

        const SizedBox(height: 10),

        SizedBox(
          width: double.infinity,
          height: 56,
          child: OutlinedButton(
            onPressed: busy ? null : _showDifficultySheet,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF777D7A),
              side: const BorderSide(color: Color(0xFFD8DEDC)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: const Text(
              '오늘은 어려워요',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ),

        const SizedBox(height: 14),

        const Center(
          child: Text(
            '완료하지 못해도 괜찮아요. '
            '나에게 맞는 속도로 진행해요.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: Color(0xFF919795),
            ),
          ),
        ),
      ],
    );
  }

  // ============================================================
  // 22. 이미 기록된 미션 상태
  // ============================================================

  Widget _buildRecordedStatusCard() {
    if (_isCompletedToday) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: const Color(0xFFEFFFF8),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: primaryColor.withValues(alpha: 0.24)),
        ),
        child: const Column(
          children: [
            Icon(Icons.check_circle_rounded, size: 48, color: primaryColor),

            SizedBox(height: 14),

            Text(
              '이미 완료한 미션이에요',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Color(0xFF151918),
              ),
            ),

            SizedBox(height: 8),

            Text(
              '오늘의 한 걸음이 정상적으로 기록되어 있어요.\n'
              '내일 새로운 미션에서 다시 만나요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.55,
                color: Color(0xFF66706C),
              ),
            ),
          ],
        ),
      );
    }

    if (_isDifficultToday) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7EC),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFFFD7A5)),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.favorite_outline_rounded,
              size: 46,
              color: orangeColor,
            ),

            const SizedBox(height: 14),

            const Text(
              '오늘은 어려웠던 미션이에요',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Color(0xFF151918),
              ),
            ),

            const SizedBox(height: 8),

            const Text(
              '오늘의 상태도 중요한 기록이에요.\n'
              '무리하지 않고 다음 활동을 이어가면 돼요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.55,
                color: Color(0xFF706A63),
              ),
            ),

            if (_difficultyReason != null &&
                _difficultyReason!.trim().isNotEmpty) ...[
              const SizedBox(height: 16),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    const Text(
                      '기록한 이유',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF97918A),
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      _difficultyReason!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF3D3A37),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE4E9E7)),
      ),
      child: const Text(
        '오늘의 미션 기록이 이미 저장되어 있어요.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Color(0xFF666C69),
        ),
      ),
    );
  }
}

// ============================================================
// 미션 정보 행
// ============================================================

class _MissionInfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _MissionInfoRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFFF0FBF7),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: const Color(0xFF00A87E), size: 22),
        ),

        const SizedBox(width: 13),

        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF888E8B),
                ),
              ),

              const SizedBox(height: 3),

              Text(
                value,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF2B302E),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
