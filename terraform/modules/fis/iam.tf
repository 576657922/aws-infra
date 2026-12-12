data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  name       = "${var.prefix}-${var.env}"
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  cluster_arn     = "arn:aws:ecs:${local.region}:${local.account_id}:cluster/${var.ecs_cluster_name}"
  task_arn_prefix = "arn:aws:ecs:${local.region}:${local.account_id}:task/${var.ecs_cluster_name}/*"
  db_arn          = "arn:aws:rds:${local.region}:${local.account_id}:db:${var.db_instance_identifier}"

  disrupt_subnet_id  = var.app_subnet_ids[var.disrupt_az_index]
  disrupt_subnet_arn = "arn:aws:ec2:${local.region}:${local.account_id}:subnet/${local.disrupt_subnet_id}"
}

# FIS が実験で引き受けるロール。FIS サービスだけが、このアカウントの実験のときだけ引き受けられる
data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["fis.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:fis:${local.region}:${local.account_id}:experiment/*"]
    }
  }
}

resource "aws_iam_role" "fis" {
  name               = "${local.name}-fis-experiment"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

# 最小権限: このクラスターのタスクの停止、この DB の再起動、このサブネットの NACL 差し替えだけ
data "aws_iam_policy_document" "fis" {
  # 実験 1: ECS タスクの停止
  statement {
    sid       = "EcsStopTask"
    actions   = ["ecs:StopTask", "ecs:DescribeTasks"]
    resources = [local.task_arn_prefix]
  }
  statement {
    sid       = "EcsListTasks"
    actions   = ["ecs:ListTasks"]
    resources = ["*"]
    condition {
      test     = "ArnEquals"
      variable = "ecs:cluster"
      values   = [local.cluster_arn]
    }
  }

  # 実験 2: RDS の強制フェイルオーバー
  statement {
    sid       = "RdsReboot"
    actions   = ["rds:RebootDBInstance"]
    resources = [local.db_arn]
  }
  statement {
    sid       = "RdsDescribe"
    actions   = ["rds:DescribeDBInstances"]
    resources = ["*"]
  }

  # 実験 3: AZ 分断。FIS は NACL を複製して managedByFIS=true タグを付け、拒否ルールを足して
  # 対象サブネットに付け替える。終了後は元の NACL に戻し、複製を削除する
  statement {
    sid       = "NaclCreateOnVpc"
    actions   = ["ec2:CreateNetworkAcl"]
    resources = ["arn:aws:ec2:${local.region}:${local.account_id}:vpc/*"]
  }
  statement {
    sid       = "NaclCreateTagged"
    actions   = ["ec2:CreateNetworkAcl"]
    resources = ["arn:aws:ec2:${local.region}:${local.account_id}:network-acl/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/managedByFIS"
      values   = ["true"]
    }
  }
  statement {
    sid       = "NaclTagOnCreate"
    actions   = ["ec2:CreateTags"]
    resources = ["arn:aws:ec2:${local.region}:${local.account_id}:network-acl/*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["CreateNetworkAcl"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/managedByFIS"
      values   = ["true"]
    }
  }
  statement {
    sid     = "NaclEditOnlyFisOwned"
    actions = ["ec2:CreateNetworkAclEntry", "ec2:DeleteNetworkAcl"]
    resources = [
      "arn:aws:ec2:${local.region}:${local.account_id}:network-acl/*",
      "arn:aws:ec2:${local.region}:${local.account_id}:vpc/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "ec2:ResourceTag/managedByFIS"
      values   = ["true"]
    }
  }
  statement {
    sid     = "NaclSwapOnTargetSubnet"
    actions = ["ec2:ReplaceNetworkAclAssociation"]
    resources = [
      local.disrupt_subnet_arn,
      "arn:aws:ec2:${local.region}:${local.account_id}:network-acl/*",
    ]
  }
  statement {
    sid = "NetworkDescribe"
    actions = [
      "ec2:DescribeVpcs",
      "ec2:DescribeSubnets",
      "ec2:DescribeNetworkAcls",
      "ec2:DescribeManagedPrefixLists",
      "ec2:GetManagedPrefixListEntries",
    ]
    resources = ["*"]
  }

  # 3 つのアクションとも、ターゲットの解決にタグ API を使う
  statement {
    sid       = "ResolveTargets"
    actions   = ["tag:GetResources"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "fis" {
  name   = "${local.name}-fis-experiment"
  role   = aws_iam_role.fis.id
  policy = data.aws_iam_policy_document.fis.json
}
