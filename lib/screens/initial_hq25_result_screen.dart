import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ============================================================
// S-TAP 초기 HQ-25 검사 결과 조회
//
// 1. 최초 검사 총점 조회
// 2. 사회화 관련 점수 (0~40)
// 3. 고립 관련 점수 (0~36)
// 4. 정서적 지지 관련 점수 (0~24)
// 5. 검사일 표시
//
// 저장된 데이터를 읽기만 하는 화면입니다.
// 검사 결과 수정, 재검사 및 데이터 저장은 하지 않습니다.
// ============================================================

class InitialHq25ResultScreen extends StatefulWidget {
  const InitialHq25ResultScreen({super.key});

  @override
  State<InitialHq25ResultScreen> createState() =>
      _InitialHq25ResultScreenState();
}

class _InitialHq25ResultScreenState extends State<InitialHq25ResultScreen> {
  static const Color primaryColor = Color(0xFF00A87E);
  static const Color backgroundColor = Color(0xFFF5FFFB);
  static const Color darkColor = Color(0xFF151918);

  static const int screeningCutoff = 41;

  late Future<Map<String, dynamic>?> _resultFuture;

  @override
  void initState() {
    super.initState();
    _resultFuture = _loadInitialResult();
  }

  // ==========================================================
  // 최초 HQ-25 검사 결과 가져오기
  // ==========================================================

  Future<Map<String, dynamic>?> _loadInitialResult() async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;

    if (user == null) {
      throw StateError('로그인 정보가 없습니다.');
    }

    final result = await supabase
        .from('hq25_assessments')
        .select()
        .eq('user_id', user.id)
        .eq('assessment_type', 'initial')
        .limit(1)
        .maybeSingle();

    return result;
  }

  // ==========================================================
  // 새로고침
  // ==========================================================

  void _reload() {
    setState(() {
      _resultFuture = _loadInitialResult();
    });
  }

  // ==========================================================
  // 점수 변환
  // ==========================================================

  int? _parseScore(dynamic value) {
    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(value?.toString() ?? '');
  }

  // ==========================================================
  // 검사 날짜
  // ==========================================================

  String _formatDate(dynamic value) {
    if (value == null) {
      return '검사일 정보 없음';
    }

    final parsed = DateTime.tryParse(value.toString());

    if (parsed == null) {
      return '검사일 정보 없음';
    }

    final local = parsed.toLocal();

    return '${local.year}년 '
        '${local.month}월 '
        '${local.day}일';
  }

  // ==========================================================
  // 기존 HQ-25 결과 설명
  // ==========================================================

  String _resultTitle(int score) {
    if (score >= screeningCutoff) {
      return '조금 더 살펴볼 필요가 있어요';
    }

    return '현재 상태를 확인했어요';
  }

  String _resultDescription(int score) {
    if (score >= screeningCutoff) {
      return '초기 검사 총점이 S-TAP에서 사용하는 '
          'HQ-25 선별 참고 기준인 41점 이상으로 나타났어요.\n\n'
          '하지만 이 결과만으로 은둔 상태나 정신건강 상태를 '
          '진단할 수는 없어요. '
          '자신의 초기 상태를 이해하는 참고자료로 활용해 주세요.';
    }

    return '초기 검사 총점이 S-TAP에서 사용하는 '
        'HQ-25 선별 참고 기준인 41점보다 낮게 나타났어요.\n\n'
        '점수가 기준보다 낮더라도 일상생활이나 '
        '사회적 관계에서 어려움을 느낄 수 있어요. '
        '이 결과는 자신의 초기 상태를 이해하기 위한 '
        '참고자료예요.';
  }

  // ==========================================================
  // 공통 카드
  // ==========================================================

  Widget _buildCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE4ECE9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }

  // ==========================================================
  // 영역별 점수 행
  //
  // 영역마다 만점이 다르므로
  // 영역별 만점 대비 비율로 막대 표시
  // ==========================================================

  Widget _buildDomainScore({
    required String title,
    required int? score,
    required int maxScore,
    required Color color,
  }) {
    final isValid = score != null && score >= 0 && score <= maxScore;

    final progress = isValid ? score / maxScore : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),

            const SizedBox(width: 9),

            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: darkColor,
                ),
              ),
            ),

            Text(
              isValid ? '$score / $maxScore점' : '점수 정보 없음',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: darkColor,
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        ClipRRect(
          borderRadius: BorderRadius.circular(100),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 10,
            backgroundColor: color.withValues(alpha: 0.12),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // 결과 없음 / 오류 화면
  // ==========================================================

  Widget _buildMessageScreen({
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: primaryColor),

            const SizedBox(height: 18),

            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: darkColor,
              ),
            ),

            const SizedBox(height: 12),

            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: Colors.grey.shade700,
              ),
            ),

            const SizedBox(height: 22),

            OutlinedButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('다시 확인하기'),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================================
  // 실제 검사 결과 화면
  // ==========================================================

  Widget _buildResult(Map<String, dynamic> result) {
    final totalScore = _parseScore(result['total_score']);

    if (totalScore == null || totalScore < 0 || totalScore > 100) {
      return _buildMessageScreen(
        icon: Icons.info_outline_rounded,
        title: '점수 정보를 확인할 수 없어요',
        message: '저장된 초기 HQ-25 총점을 읽지 못했어요.',
      );
    }

    // --------------------------------------------------------
    // 세 영역의 점수
    //
    // 이미 HQ-25 검사 시 계산하여 저장된 값
    // --------------------------------------------------------

    final socializationScore = _parseScore(result['socialization_score']);

    final isolationScore = _parseScore(result['isolation_score']);

    final emotionalSupportScore = _parseScore(
      result['emotional_support_score'],
    );

    final testDate = _formatDate(result['created_at']);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ==================================================
          // 상단 소개
          // ==================================================

          const Center(
            child: Text(
              '나의 첫 번째 기록',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w900,
                color: darkColor,
              ),
            ),
          ),

          const SizedBox(height: 8),

          Center(
            child: Text(
              'S-TAP을 처음 시작했을 때의 '
              'HQ-25 검사 결과예요.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: Colors.grey.shade700,
              ),
            ),
          ),

          const SizedBox(height: 26),

          // ==================================================
          // HQ-25 총점 카드
          // ==================================================
          _buildCard(
            child: Column(
              children: [
                const Text(
                  'HQ-25 초기 검사 총점',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.black54,
                  ),
                ),

                const SizedBox(height: 18),

                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$totalScore',
                      style: const TextStyle(
                        fontSize: 62,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        color: primaryColor,
                      ),
                    ),

                    const Padding(
                      padding: EdgeInsets.only(left: 6, bottom: 7),
                      child: Text(
                        '/ 100점',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Colors.black45,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: totalScore / 100,
                    minHeight: 10,
                    backgroundColor: const Color(0xFFE7F1ED),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      primaryColor,
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE7FBF3),
                    borderRadius: BorderRadius.circular(100),
                  ),
                  child: const Text(
                    '선별 참고 기준 · 41점',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: primaryColor,
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                const Divider(),

                const SizedBox(height: 12),

                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: Colors.black45,
                    ),

                    const SizedBox(width: 8),

                    Text(
                      testDate,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ==================================================
          // 추가 기능: 세 영역별 점수
          // ==================================================
          _buildCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.bar_chart_rounded,
                      color: primaryColor,
                      size: 25,
                    ),

                    SizedBox(width: 10),

                    Text(
                      '영역별 상세 점수',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: darkColor,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                Text(
                  '최초 검사에서 나타난 '
                  '세 영역의 점수를 확인해 보세요.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Colors.grey.shade600,
                  ),
                ),

                const SizedBox(height: 25),

                // 사회화 관련 (10문항, 최대 40점)
                _buildDomainScore(
                  title: '사회화 관련',
                  score: socializationScore,
                  maxScore: 40,
                  color: primaryColor,
                ),

                const SizedBox(height: 25),

                // 고립 관련 (9문항, 최대 36점)
                _buildDomainScore(
                  title: '고립 관련',
                  score: isolationScore,
                  maxScore: 36,
                  color: const Color(0xFF5278CE),
                ),

                const SizedBox(height: 25),

                // 정서적 지지 관련 (6문항, 최대 24점)
                _buildDomainScore(
                  title: '정서적 지지 관련',
                  score: emotionalSupportScore,
                  maxScore: 24,
                  color: const Color(0xFFDF9640),
                ),

                const SizedBox(height: 24),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F8F7),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text(
                    '각 영역은 문항 수와 만점이 다르므로 '
                    '점수의 크기만으로 영역 간 어려움의 '
                    '정도를 직접 비교할 수 없어요.\n\n'
                    '영역별 점수는 초기 상태를 살펴보기 위한 '
                    '참고자료이며, 각 영역에 별도의 '
                    '진단 기준을 적용하지 않아요.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: Colors.black54,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ==================================================
          // 검사 결과 안내
          // ==================================================
          _buildCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.eco_rounded,
                      color: primaryColor,
                      size: 25,
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Text(
                        _resultTitle(totalScore),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: darkColor,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                Text(
                  _resultDescription(totalScore),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.65,
                    color: Colors.grey.shade800,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ==================================================
          // 유의사항
          // ==================================================
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F5F3),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 21,
                  color: Colors.grey.shade700,
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Text(
                    '이 결과는 최초 검사 당시의 '
                    '응답을 바탕으로 계산된 점수예요.\n\n'
                    '현재 상태와 다를 수 있으며, '
                    '점수만으로 은둔 여부나 '
                    '정신건강 상태를 확정하지 않아요.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.55,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),

          // ==================================================
          // 마이페이지로 돌아가기
          // ==================================================
          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              style: FilledButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                '마이페이지로 돌아가기',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================================
  // 메인 화면
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor,

      appBar: AppBar(
        backgroundColor: backgroundColor,
        surfaceTintColor: backgroundColor,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          '초기 HQ-25 결과',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: darkColor,
          ),
        ),
      ),

      body: SafeArea(
        child: FutureBuilder<Map<String, dynamic>?>(
          future: _resultFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(color: primaryColor),
              );
            }

            if (snapshot.hasError) {
              return _buildMessageScreen(
                icon: Icons.error_outline_rounded,
                title: '결과를 불러오지 못했어요',
                message:
                    '인터넷 연결과 로그인 상태를 '
                    '확인한 뒤 다시 시도해 주세요.',
              );
            }

            final result = snapshot.data;

            if (result == null) {
              return _buildMessageScreen(
                icon: Icons.assignment_outlined,
                title: '초기 검사 기록이 없어요',
                message:
                    '아직 저장된 HQ-25 초기 검사 '
                    '결과를 찾지 못했어요.',
              );
            }

            return _buildResult(result);
          },
        ),
      ),
    );
  }
}
