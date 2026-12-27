variable "create_resource_group" {
  type     = bool
  nullable = false
}

variable "resource_group_id" {
  type        = string
  description = "ARM ID of the existing group, or of the group to create (the name comes from the last segment)."
}

variable "location" {
  type = string
}
