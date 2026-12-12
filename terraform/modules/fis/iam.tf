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

# FIS 做实验时扮演的角色：只有 FIS 服务能扮演，而且只能是本账号发起的实验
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

# 最小权限：只能停这个集群的任务、只能重启这一台 DB、只能给这一个子网换 NACL
data "aws_iam_policy_document" "fis" {
  # 实验 1：停 ECS 任务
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

  # 实验 2：RDS 强制切主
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

  # 实验 3：断 AZ。FIS 会复制一份 NACL，打上 managedByFIS=true 标签，加拒绝规则，
  # 换到目标子网上；结束后换回原来的 NACL 并删掉复制品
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

  # 三个动作都会用标签 API 解析目标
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
