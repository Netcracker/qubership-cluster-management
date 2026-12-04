# The ingress rules became one per CIDR.
moved {
  from = aws_vpc_security_group_ingress_rule.http
  to   = aws_vpc_security_group_ingress_rule.http["0.0.0.0/0"]
}

moved {
  from = aws_vpc_security_group_ingress_rule.https[0]
  to   = aws_vpc_security_group_ingress_rule.https["0.0.0.0/0"]
}
