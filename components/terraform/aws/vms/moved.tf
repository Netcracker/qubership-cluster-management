# Rules and the security group get `count` (see `security_group_ids`): the old addresses move to index 0.

moved {
  from = aws_security_group.main
  to   = aws_security_group.main[0]
}

moved {
  from = aws_vpc_security_group_egress_rule.outbound
  to   = aws_vpc_security_group_egress_rule.outbound[0]
}

moved {
  from = aws_vpc_security_group_ingress_rule.internal
  to   = aws_vpc_security_group_ingress_rule.internal[0]
}
