removed {
  from = aws_iam_openid_connect_provider.github

  lifecycle {
    destroy = false
  }
}
