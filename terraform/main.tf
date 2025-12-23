terraform {
  required_providers {
    yandex = {
      source = "yandex-cloud/yandex"
      version = ">= 0.13"
    }

    helm = {
      source  = "hashicorp/helm"
      version = ">= 2.0.0"
    }

    kubernetes = {
        version = ">= 2.0.0"
        source = "hashicorp/kubernetes"
    }

    kubectl = {
      source = "gavinbunney/kubectl"
      version = "1.14.0"
    }
  }
}

# declare providers
provider "yandex" {
  zone = var.cluster_zone
  service_account_key_file = "/home/otus/key.json"
}

provider "helm" {
  kubernetes {
    config_path = "~/.kube/config"
  }
}

provider "kubectl" {
  load_config_file       = false
  host                   = data.yandex_kubernetes_cluster.my_cluster.external_v4_address
  cluster_ca_certificate = base64decode(data.yandex_kubernetes_cluster.my_cluster.cluster_ca_certificate)
  config_path            = "~/.kube/config"
}

provider "kubernetes" {
  config_path = "~/.kube/config"
}

# Get cluster data
data "yandex_kubernetes_cluster" "my_cluster" {
  cluster_id = var.cluster_id
}

# Create prometheus namespace
resource "kubernetes_namespace" "kube-namespace" {
  metadata {
    name = "prometheus"
  }
}

# Create grafana ingress
resource "kubernetes_ingress_v1" "grafana" {
  metadata {
    name = "grafana-ingress"
    namespace = "prometheus"
    annotations = {
      "cert-manager.io/cluster-issuer": "yc-clusterissuer"
      "nginx.ingress.kubernetes.io/rewrite-target": "/"
    }
  }

  spec {
    ingress_class_name = "nginx"
    tls {
      hosts = ["grafana.skorogod.ru"]
      secret_name = "grafana-cert"
    }
    rule {
      host = "grafana.skorogod.ru"
      http {
        path {
          path = "/"
          backend {
            service {
              name = "prometheus-grafana"
              port {
                number = 3000
              }
            }
          }
        }
      }
    }
  }
}

# installl prometheus helm release
resource "helm_release" "prometheus" {
  name       = "prometheus"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  namespace  = "prometheus"
  create_namespace = true
  version    = "45.7.1"
  values = [
    file("values.yaml")
  ]
  timeout = 2000
  
  set {
    name  = "podSecurityPolicy.enabled"
    value = true
  }

  set {
    name  = "server.persistentVolume.enabled"
    value = false
  }

  # You can provide a map of value using yamlencode. Don't forget to escape the last element after point in the name
  set {
    name = "server\\.resources"
    value = yamlencode({
      limits = {
        cpu    = "200m"
        memory = "50Mi"
      }
      requests = {
        cpu    = "100m"
        memory = "30Mi"
      }
    })
  }
}

# Create prometheus namespace
resource "kubernetes_namespace" "kube-loki-namespace" {
  metadata {
    name = "loki"
  }
}

resource "helm_release" "loki" {
  name             = "loki"
  repository       = "https://grafana.github.io/helm-charts"
  chart            = "loki-stack"
  namespace        = "loki"
  values = [
    file("./values-loki.yaml")
  ]
}

# Create grafana ingress
resource "kubernetes_ingress_v1" "loki" {
  metadata {
    name = "loki-ingress"
    namespace = "loki"
    annotations = {
      "cert-manager.io/cluster-issuer": "yc-clusterissuer"
      "nginx.ingress.kubernetes.io/rewrite-target": "/"
    }
  }

  spec {
    ingress_class_name = "nginx"
    tls {
      hosts = ["loki.skorogod.ru"]
      secret_name = "loki-cert"
    }
    rule {
      host = "loki.skorogod.ru"
      http {
        path {
          path = "/"
          backend {
            service {
              name = "loki"
              port {
                number = 3100
              }
            }
          }
        }
      }
    }
  }
}