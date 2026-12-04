# 【待定】management 的 state 放哪，开发文档没写。
# 第一版先用本地 state（terraform.tfstate 已在 .gitignore 里，不会进仓库），
# 内容只有 Budget 和异常检测，丢了也能 import 回来。
# 第二阶段要在这里管 OU/SCP/组织 CloudTrail 时，再在管理账号建一个 state 桶迁过去。
