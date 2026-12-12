# 【未決】management の state の置き場所は開発計画書に記載なし。
# 第 1 版はローカル state（terraform.tfstate は .gitignore 済みでリポジトリに入らない）。
# 中身は Budget・異常検知・コスト配分タグだけなので、失っても import で戻せる。
# 第 2 フェーズで OU / SCP / 組織の CloudTrail を管理するときに、管理アカウントに state バケットを作って移す。
