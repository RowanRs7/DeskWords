# 雅思词库

共 4,794 个不同的英文词条，来自 [english-learning](https://github.com/wdjiangdev/english-learning/blob/main/data/ielts.json)。作者按 [ECDICT](https://github.com/skywind3000/ECDICT) 的 `ielts` 标签筛选并整理了英式音标。此表供备考参考，未按考试频率排序。详见[来源说明](https://github.com/wdjiangdev/english-learning/blob/main/data/NOTICE.txt)及 [ECDICT 的 MIT 许可](LICENSE-ECDICT.txt)。

- `ielts.json` 是原始文件，每项为 [英文, 音标, 含词性的中文释义]。Git blob SHA 为 `64bd4cb2efe96604e2328fdccfe20654e1571f0e`。
- `ielts.csv` 使用 UTF-8 BOM，列名对应桌词的 Word 字段。english 为英文，ipa 去掉了音标两侧的斜杠，part 提取释义开头的词性，其余词性和释义保留在 meaning 中。原文未标明词性的 11 条记录将 part 留空。
