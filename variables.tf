variable "clouds" {
  type = map(object({
    cidr = string
    asn  = number
  }))
  default = {
    aws   = { cidr = "10.10.0.0/16", asn = 64512 }
    gcp   = { cidr = "10.20.0.0/16", asn = 64514 }
    azure = { cidr = "10.30.0.0/16", asn = 65010 }
  }

  validation {
    condition     = length(distinct([for c in values(var.clouds) : c.asn])) == length(var.clouds)
    error_message = "duplicate ASN"
  }

  validation {
    condition     = !contains([for c in values(var.clouds) : c.asn], 65515)
    error_message = "don't use 65515 (azure default)"
  }

  # no ipnet functions in terraform, so compare networks at the shorter prefix
  validation {
    condition = alltrue(flatten([
      for a_name, a in var.clouds : [
        for b_name, b in var.clouds : (
          a_name == b_name ? true :
          (
            floor(
              sum([for i, o in split(".", split("/", a.cidr)[0]) : tonumber(o) * pow(256, 3 - i)])
              / pow(2, 32 - min(tonumber(split("/", a.cidr)[1]), tonumber(split("/", b.cidr)[1])))
            ) !=
            floor(
              sum([for i, o in split(".", split("/", b.cidr)[0]) : tonumber(o) * pow(256, 3 - i)])
              / pow(2, 32 - min(tonumber(split("/", a.cidr)[1]), tonumber(split("/", b.cidr)[1])))
            )
          )
        )
      ]
    ]))
    error_message = "cloud CIDRs overlap"
  }
}

variable "inside_supernet" {
  type    = string
  default = "169.254.21.0/24"
}

variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "gcp_project" {
  type = string
}

variable "gcp_region" {
  type    = string
  default = "asia-south1"
}

variable "azure_subscription_id" {
  type = string
}

variable "azure_location" {
  type    = string
  default = "centralindia"
}

variable "name" {
  type    = string
  default = "mesh"
}
