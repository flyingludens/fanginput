/// 拼音音节表与模糊音派生。
///
/// 音节集合是标准普通话音节表（含 nv/lv、nue/lue 等 v 形写法）。
/// 模糊音规则与 mac 端 Rime 的 speller algebra 对齐（见 mac/README）：
///   zh/ch/sh ↔ z/c/s 双向，n/l 双向。打 "zong" 能出「中」，打 "lan" 能出「男」。
enum Syllabary {
    // 按空格与换行一起切：多行字面量里行首缩进的 \n 必须去掉，
    // 否则行边界音节（bu/ao/ba/ca…）变成 "bu\nca" 这类污染 token，
    // 精确匹配永远落空，输入直接废掉（2026-11-16 事故）
    static let syllables: Set<String> = Set(
        allSyllables.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
    )

    /// 输入串（一个音节的键盘字母）→ 可能的规范音节 [(音节, 是否模糊派生)]。
    /// 构造一次，查询时只查表。
    static let fuzzyKeyMap: [String: [(syllable: String, fuzzy: Bool)]] = {
        var map: [String: [(String, Bool)]] = [:]
        func add(_ key: String, _ syllable: String, _ fuzzy: Bool) {
            map[key, default: []].append((syllable, fuzzy))
        }
        for s in syllables {
            add(s, s, false)  // 精确
            // zh/ch/sh → z/c/s：打 "zong" 匹配 zhong
            if s.hasPrefix("zh") || s.hasPrefix("ch") || s.hasPrefix("sh") {
                let stripped = String(s.dropFirst())
                if !syllables.contains(stripped) || true {  // 双向都加，重复键合并
                    add(stripped, s, true)
                }
            }
            // z/c/s → zh/ch/sh：打 "zhang" 也能匹配 zang（Rime 双向 derive）
            if s.hasPrefix("z") || s.hasPrefix("c") || s.hasPrefix("s") {
                let withH = s + "h"
                if syllables.contains(withH) {
                    add(withH, s, true)
                }
            }
            // n/l 双向
            if s.hasPrefix("n") {
                let twin = "l" + s.dropFirst()
                if syllables.contains(twin) { add(twin, s, true) }
            } else if s.hasPrefix("l") {
                let twin = "n" + s.dropFirst()
                if syllables.contains(twin) { add(twin, s, true) }
            }
        }
        return map
    }()

    /// 音节首字母集合（切分时快速排除不可能的起点）。
    static let initialLetters: Set<Character> = Set(syllables.map { $0.first! })

    /// 剩余输入是某个**更长**音节的严格前缀时的最长长度（末段前缀补全用）。
    /// "sh" → 2（sha/shu/… 都比它长）；"bu" → 0（没有以 bu 开头的更长音节）。
    static func strictPrefixLength(of s: String) -> Int {
        var best = 0
        let maxLen = min(6, s.count)
        for len in (1 ... maxLen).reversed() {
            let candidate = String(s.prefix(len))
            let isStrictPrefix = syllables.contains {
                $0.hasPrefix(candidate) && $0.count > candidate.count
            }
            if isStrictPrefix {
                best = len
                break
            }
        }
        return best
    }

    private static let allSyllables = """
    a ai an ang ao
    ba bai ban bang bao bei ben beng bi bian biao bin bing bo bu
    ca cai can cang cao ce cen ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui chun chuo ci cong cou cu cuan cui cun cuo
    dai dan dang dao de dei den deng di dia dian diao die ding diu dong dou du duan dui dun duo
    e ei en er
    fa fan fang fei fen feng fo fou fu
    ga gai gan gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo
    hai han hang hao he hei hen heng hong hou hu hua huai huan huang hui hun huo
    ji jia jian jiang jiao jie jin jing jiong jiu ju juan jue jun
    ka kai kan kang kao ke ken keng kong kou ku kua kuai kuan kuang kui kun kuo
    la lai lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan lun luo lv lue
    ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu
    nai nan nang nao ne nei nen neng ni nian niang niao nie nin ning niu nong nou nu nuan nuo nv nue
    o ou
    pai pan pang pao pei pen peng pi pian piao pie pin ping po pou pu
    qi qia qian qiang qiao qie qin qing qiong qiu qu quan que qun
    ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo
    sa sai san sang sao se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui shun shuo si song sou su suan sui sun suo
    tai tan tang tao te teng ti tian tiao tie ting tong tou tu tuan tui tun tuo
    wa wai wan wang wei wen weng wo wu
    xi xia xian xiang xiao xie xin xing xiong xiu xu xuan xue xun
    ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun
    zai zan zang zao ze zei zen zeng zha zhai zhan zhang zhao zhe zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui zhun zhuo zi zong zou zu zuan zui zun zuo
    """
}
