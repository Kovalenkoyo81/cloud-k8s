output "workers" {
  description = "Worker VMs: name => { public_ip, private_ip }"
  value = {
    for name, vm in oci_core_instance.this : name => {
      public_ip  = vm.public_ip
      private_ip = vm.private_ip
    }
  }
}
